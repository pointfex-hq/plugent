import http.client
import json
import os
import socket
import tempfile
import threading
import unittest
from types import SimpleNamespace
from unittest.mock import Mock

import numpy as np

import encoder


class FakeTokenizer:
    """Pads to the longest text. Token ids are 1 for padding and 5 for every character."""

    def __init__(self):
        self.seen = []

    def token_to_id(self, token):
        return 1 if token == "<pad>" else None

    def enable_truncation(self, max_length):
        self.max_length = max_length

    def enable_padding(self, pad_id, pad_token):
        self.pad_id = pad_id

    def encode_batch(self, texts):
        self.seen.extend(texts)
        width = max(len(text) for text in texts)
        return [
            SimpleNamespace(ids=[5] * len(text) + [1] * (width - len(text)),
                            attention_mask=[1] * len(text) + [0] * (width - len(text)))
            for text in texts
        ]


def fake_session(hidden_for):
    session = Mock()
    session.get_inputs.return_value = [SimpleNamespace(name="input_ids"), SimpleNamespace(name="attention_mask")]
    session.run.side_effect = lambda _outputs, feeds: [hidden_for(feeds)]
    return session


class EncoderPoolingTest(unittest.TestCase):
    def test_mean_pools_over_real_tokens_and_normalizes(self):
        def hidden_for(feeds):
            batch, width = feeds["input_ids"].shape
            hidden = np.zeros((batch, width, encoder.DIMENSIONS), dtype=np.float32)
            hidden[:, :, 0] = 3.0
            hidden[:, :, 1] = np.where(feeds["attention_mask"] == 1, 4.0, 1000.0)
            return hidden

        tokenizer = FakeTokenizer()
        vectors = encoder.Encoder(fake_session(hidden_for), tokenizer).encode(["ab", "abcdef"], "query: ")
        self.assertEqual(tokenizer.seen, ["query: ab", "query: abcdef"])
        self.assertEqual(tokenizer.max_length, encoder.MAX_TOKENS)
        for vector in vectors:
            self.assertEqual(len(vector), encoder.DIMENSIONS)
            self.assertAlmostEqual(vector[0], 0.6, places=5)
            self.assertAlmostEqual(vector[1], 0.8, places=5)
            self.assertAlmostEqual(float(np.dot(vector, vector)), 1.0, places=5)

    def test_sends_zero_token_types_only_when_the_model_expects_them(self):
        session = fake_session(lambda feeds: np.ones((1, feeds["input_ids"].shape[1], encoder.DIMENSIONS), dtype=np.float32))
        session.get_inputs.return_value.append(SimpleNamespace(name="token_type_ids"))
        encoder.Encoder(session, FakeTokenizer()).encode(["abc"], "passage: ")
        feeds = session.run.call_args.args[1]
        self.assertEqual(feeds["token_type_ids"].tolist(), [[0] * len("passage: abc")])


class EncoderChecksumTest(unittest.TestCase):
    def test_rejects_a_model_file_with_another_digest(self):
        with tempfile.NamedTemporaryFile(delete=False) as handle:
            handle.write(b"not the pinned model")
        try:
            with self.assertRaisesRegex(ValueError, "checksum"):
                encoder.verified(handle.name, encoder.MODEL_DIGEST, "text model")
        finally:
            os.unlink(handle.name)


class EncoderHttpTest(unittest.TestCase):
    def setUp(self):
        self.server = encoder.EncoderServer(("127.0.0.1", 0), encoder.Handler)
        self.server.encoder = Mock()
        self.server.encoder.encode.side_effect = lambda texts, _prefix: [[1.0] + [0.0] * (encoder.DIMENSIONS - 1) for _ in texts]
        self.thread = threading.Thread(target=self.server.serve_forever, daemon=True)
        self.thread.start()

    def tearDown(self):
        self.server.shutdown()
        self.server.server_close()

    def post(self, path, body, content_type="application/json"):
        connection = http.client.HTTPConnection(*self.server.server_address, timeout=2)
        payload = body if isinstance(body, bytes) else json.dumps(body).encode()
        connection.request("POST", path, payload, {"Content-Type": content_type})
        response = connection.getresponse()
        data = response.read()
        connection.close()
        return response.status, data

    def test_embeds_queries_and_passages_with_their_prefix(self):
        status, data = self.post("/embed/query", {"texts": ["  winter   coat "]})
        self.assertEqual(status, 200)
        payload = json.loads(data)
        self.assertEqual(payload["version"], encoder.VERSION)
        self.assertEqual(len(payload["embeddings"]), 1)
        self.server.encoder.encode.assert_called_with(["winter coat"], "query: ")
        self.assertEqual(self.post("/embed/passage", {"texts": ["a", "b"]})[0], 200)
        self.server.encoder.encode.assert_called_with(["a", "b"], "passage: ")

    def test_rejects_unknown_paths_types_and_malformed_texts(self):
        self.assertEqual(self.post("/embed", {"texts": ["a"]})[0], 404)
        self.assertEqual(self.post("/embed/query", b"a", content_type="text/plain")[0], 400)
        self.assertEqual(self.post("/embed/query", b"x" * (encoder.MAX_BYTES + 1))[0], 400)
        for body in [{"texts": []}, {"texts": ["   "]}, {"texts": [3]}, {"texts": ["a"] * (encoder.MAX_TEXTS + 1)},
                     {"texts": ["a" * (encoder.MAX_TEXT_CHARS + 1)]}, ["a"], b"{not json"]:
            self.assertEqual(self.post("/embed/query", body)[0], 422, body)
        self.assertEqual(self.server.encoder.encode.call_count, 0)


class EncoderConnectionsTest(unittest.TestCase):
    def test_worker_burst_connects_while_inference_is_busy(self):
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
