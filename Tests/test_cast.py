"""No device, Python packages or network required."""
import contextlib
import io
import time
import unittest
from types import SimpleNamespace
from unittest.mock import Mock

from Tools.cast_remote import Commands, MEDIA, Session


class ReceiverTest(unittest.TestCase):
    def setUp(self):
        self.player = Mock()
        self.player.status = SimpleNamespace(
            player_state="PAUSED", player_is_paused=True, media_session_id=3,
            supports_queue_next=True, supports_queue_prev=True)
        self.cast = Mock(media_controller=self.player)
        self.cast.socket_client.is_connected = True
        self.cast.status = SimpleNamespace(
            session_id="A", namespaces=[MEDIA], volume_level=.6, volume_control_type="master")
        self.session = Session()
        self.assertTrue(self.status().endswith(" 60"))

    def status(self):
        with contextlib.redirect_stdout(io.StringIO()) as out:
            self.session.report(self.cast)
        return out.getvalue().strip()

    def send(self, op, age=0):
        return self.session.dispatch(self.cast, (self.session.key, op, time.monotonic() - age))

    def test_toggle(self):
        self.send("toggle")
        self.player.play.assert_called_once()
        self.player.status.player_state = "PLAYING"
        self.player.status.player_is_paused = False
        self.send("toggle")
        self.player.pause.assert_called_once()

    def test_queue(self):
        self.send("next")
        self.send("previous")
        self.player.queue_next.assert_called_once()
        self.player.queue_prev.assert_called_once()
        self.player.status.supports_queue_next = False
        self.assertIn("No next", self.send("next"))
        self.player.queue_next.assert_called_once()
        self.player.seek.assert_not_called()

    def test_volume(self):
        self.send("0")
        self.send("101")
        self.cast.set_volume.assert_called_once_with(0, timeout=3)
        self.cast.status.volume_control_type = "fixed"
        self.assertIn("fixed", self.send("48"))
        self.cast.set_volume.assert_called_once()

    def test_new_session_and_stale_gestures(self):
        self.send("70", age=3)
        key = self.session.key
        self.player.status.media_session_id = 4
        self.send("70")
        self.status()
        self.assertNotEqual(key, self.session.key)
        self.session.dispatch(self.cast, (key, "70", time.monotonic()))
        self.cast.set_volume.assert_not_called()

    def test_disconnect(self):
        self.cast.socket_client.is_connected = False
        self.assertEqual(self.status(), "local")
        self.send("toggle")
        self.player.play.assert_not_called()

    def test_idle(self):
        self.player.status.player_state = "IDLE"
        self.assertEqual(self.status(), "local")

    def test_coalesce(self):
        commands = Commands()
        for op in ["56", "58", "60", "toggle", "62", "64"]:
            commands.items.put(("key", op, time.monotonic()))
        self.assertEqual([commands.get()[1] for _ in range(3)], ["60", "toggle", "64"])


if __name__ == "__main__":
    unittest.main()
