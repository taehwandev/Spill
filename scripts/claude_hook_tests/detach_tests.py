"""Detached backlog processing: nothing lost or double counted after the hook exits."""

import json
import os
import signal
import subprocess
import sys
import time
import unittest

from .fixtures import HookRegressionCase, LABEL_ENV, record


def span_events(fixture):
    """Queued events by span id; a span queued twice must carry identical usage."""
    spans = {}
    inbox = fixture.hook.INBOX_DIR
    for path in sorted(inbox.glob("*.json*")) if inbox.is_dir() else []:
        for line in path.read_text().splitlines():
            event = json.loads(line)
            usage = (event["run_id"], event["input_tokens"], event["output_tokens"], event["created_at"])
            assert spans.setdefault(event["span_id"], usage) == usage
    return spans


@unittest.skipUnless(hasattr(os, "fork"), "needs fork")
class DetachedRunTests(HookRegressionCase):
    def environment(self, inline_bytes=0):
        hook = self.f.hook
        return {
            **LABEL_ENV,
            "HOME": str(self.f.root),
            "SPILL_TOKEN_USAGE_INBOX_DIR": str(hook.INBOX_DIR),
            "SPILL_TOKEN_USAGE_SESSION_STATE_DIR": str(hook.SESSION_STATE_DIR),
            "SPILL_TOKEN_USAGE_LABEL_FILE": str(hook.LABEL_FILE),
            "SPILL_TOKEN_USAGE_DIAGNOSTICS_DIR": str(hook.DIAGNOSTICS_DIR),
            "SPILL_TOKEN_USAGE_INLINE_SCAN_BYTES": str(inline_bytes),
        }

    def start(self, inline_bytes=0, **kwargs):
        process = subprocess.Popen(
            [sys.executable, "-B", str(self.f.adapter)], stdin=subprocess.PIPE,
            stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True,
            env=self.environment(inline_bytes), cwd=self.f.root, **kwargs,
        )
        process.stdin.write(json.dumps(self.f.payload()))
        process.stdin.close()
        process.stdin = None
        return process

    def finish(self, process):
        # communicate() returns only once every holder of the pipes has let go.
        self.assertEqual(process.communicate(timeout=10), ("", ""))
        self.assertEqual(process.returncode, 0)

    def wait_until(self, condition):
        deadline = time.monotonic() + 10
        while not condition():
            self.assertLess(time.monotonic(), deadline, "detached hook did not finish")
            time.sleep(0.01)

    def consumed(self):
        try:
            return self.f.state()["byte_offset"] == self.f.source.stat().st_size
        except (OSError, ValueError):
            return False

    def block_labelling(self):
        """Hold the worker before it queues anything, until release_labelling()."""
        os.mkfifo(self.f.hook.LABEL_TIMELINE_FILE)

    def release_labelling(self):
        writer = []

        def opened():
            try:
                writer.append(os.open(self.f.hook.LABEL_TIMELINE_FILE, os.O_WRONLY | os.O_NONBLOCK))
            except OSError:
                return False
            return True

        self.wait_until(opened)
        os.close(writer[0])

    def test_hook_exits_and_releases_pipes_while_the_backlog_is_pending(self):
        self.f.write([record(0), record(1)])
        self.block_labelling()
        self.finish(self.start())
        self.assertEqual(span_events(self.f), {})
        self.release_labelling()
        self.wait_until(self.consumed)
        self.assertEqual(len(span_events(self.f)), 2)

    def test_small_backlog_stays_inline(self):
        self.f.write([record()])
        self.finish(self.start(inline_bytes=1 << 20))
        self.assertTrue(self.consumed())
        self.assertEqual(len(span_events(self.f)), 1)

    def test_worker_survives_a_kill_of_the_hook_process_group(self):
        self.f.write([record(0), record(1)])
        self.block_labelling()
        process = self.start(start_new_session=True)
        self.finish(process)
        try:
            os.killpg(process.pid, signal.SIGKILL)
        except ProcessLookupError:
            pass  # the group is already empty, so the worker is not in it
        self.release_labelling()
        self.wait_until(self.consumed)
        self.assertEqual(len(span_events(self.f)), 2)

    def test_subagent_backlog_alone_is_handed_off_and_recorded(self):
        self.f.write([record()])
        self.finish(self.start(inline_bytes=1 << 20))
        child = self.f.source.with_suffix("") / "subagents" / "agent-000001.jsonl"
        self.f.write([record(1)], source=child)
        self.finish(self.start())
        self.wait_until(lambda: len(span_events(self.f)) == 2)

    def test_concurrent_runs_record_every_span_once_by_identity(self):
        self.f.write([record(index) for index in range(200)])
        processes = [self.start(inline_bytes=limit) for limit in (0, 1 << 20) * 4]
        for process in processes:
            self.finish(process)
        self.wait_until(lambda: self.consumed() and len(span_events(self.f)) == 200)
        self.assertEqual(self.f.state()["next_turn_index"], 200)
        self.f.write([record(index) for index in range(201)])
        self.finish(self.start(inline_bytes=1 << 20))
        self.assertEqual(len(span_events(self.f)), 201)

    def test_kill_between_queueing_and_checkpoint_replays_the_same_spans(self):
        self.f.write([record(0), record(1)])
        script = (
            "import importlib.util, os, signal, sys\n"
            "spec = importlib.util.spec_from_file_location('hook', sys.argv[1])\n"
            "hook = importlib.util.module_from_spec(spec)\n"
            "spec.loader.exec_module(hook)\n"
            "hook._save_session_state = lambda *args: os.kill(os.getpid(), signal.SIGKILL)\n"
            "hook.main()\n"
        )
        killed = subprocess.run(
            [sys.executable, "-B", "-c", script, str(self.f.adapter)], input=json.dumps(self.f.payload()),
            text=True, capture_output=True, env=self.environment(1 << 20), timeout=10,
        )
        self.assertEqual(killed.returncode, -signal.SIGKILL)
        before = span_events(self.f)
        self.assertEqual(len(before), 2)
        self.assertFalse(self.consumed())
        self.finish(self.start())
        self.wait_until(self.consumed)
        self.assertEqual(span_events(self.f), before)

    def test_detached_run_leaves_the_live_label_for_the_next_turn(self):
        self.f.write([record()])
        self.f.hook.LABEL_FILE.write_text(json.dumps({"ai_tool": "claude", "task_type": "testing", "stage": "verify"}))
        self.finish(self.start())
        self.wait_until(self.consumed)
        self.assertTrue(self.f.hook.LABEL_FILE.exists())
