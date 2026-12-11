import socket
import unittest

import encoder


class EncoderConnectionsTest(unittest.TestCase):
    def test_worker_burst_connects_while_inference_is_busy(self):
        # Not accepting requests models the single inference handler being busy.
        # Real TCP handshakes still need to fit within the Ruby connect deadline.
        clients = []
        with encoder.EncoderServer(("127.0.0.1", 0), encoder.Handler) as server:
            try:
                for _ in range(12):
                    clients.append(socket.create_connection(server.server_address, timeout=0.5))
                self.assertEqual(len(clients), 12)
            finally:
                for client in clients:
                    client.close()


if __name__ == "__main__":
    unittest.main()
