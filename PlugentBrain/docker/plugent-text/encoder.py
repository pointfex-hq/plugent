"""Local multilingual text encoder for Plugent hybrid search.

POST /embed/query or /embed/passage with {"texts": [...]} returns
{"version": VERSION, "embeddings": [[...384 floats...], ...]}. e5 models expect the
"query: " and "passage: " prefixes, which this server adds. Vectors are mean pooled over
the attention mask and L2 normalized, so a dot product is the cosine similarity.
"""

import hashlib
import json
import os
import socket
from http.server import BaseHTTPRequestHandler, HTTPServer

import numpy as np
import onnxruntime as ort
from tokenizers import Tokenizer

VERSION = "multilingual-e5-small-ca456c06-mean-v1"
MODEL_DIGEST = "ca456c06b3a9505ddfd9131408916dd79290368331e7d76bb621f1cba6bc8665"
TOKENIZER_DIGEST = "0b44a9d7b51c3c62626640cda0e2c2f70fdacdc25bbbd68038369d14ebdf4c39"
DIMENSIONS = 384
MAX_TOKENS = 256
MAX_BYTES = 128 * 1024
MAX_TEXTS = 32
MAX_TEXT_CHARS = 4000
PREFIXES = {"/embed/query": "query: ", "/embed/passage": "passage: "}


class Encoder:
    def __init__(self, session, tokenizer):
        self.session = session
        self.tokenizer = tokenizer
        self.inputs = {entry.name for entry in session.get_inputs()}
        pad_id = tokenizer.token_to_id("<pad>")
        tokenizer.enable_truncation(max_length=MAX_TOKENS)
        tokenizer.enable_padding(pad_id=1 if pad_id is None else pad_id, pad_token="<pad>")

    def encode(self, texts, prefix):
        encodings = self.tokenizer.encode_batch([prefix + text for text in texts])
        ids = np.array([encoding.ids for encoding in encodings], dtype=np.int64)
        mask = np.array([encoding.attention_mask for encoding in encodings], dtype=np.int64)
        feeds = {"input_ids": ids, "attention_mask": mask}
        if "token_type_ids" in self.inputs:
            feeds["token_type_ids"] = np.zeros_like(ids)
        hidden = self.session.run(None, feeds)[0]
        weights = mask[..., None].astype(np.float32)
        pooled = (hidden * weights).sum(axis=1) / np.maximum(weights.sum(axis=1), 1e-9)
        norms = np.linalg.norm(pooled, axis=1, keepdims=True)
        return (pooled / np.maximum(norms, 1e-12)).tolist()


def verified(filename, digest, label):
    with open(filename, "rb") as handle:
        if hashlib.file_digest(handle, "sha256").hexdigest() != digest:
            raise ValueError(f"Unexpected {label} checksum")
    return filename


def load_encoder():
    ort.disable_telemetry_events()
    folder = os.environ.get("PLUGENT_TEXT_MODEL_DIR", "/model")
    model = verified(os.path.join(folder, "model.onnx"), MODEL_DIGEST, "text model")
    tokenizer = verified(os.path.join(folder, "tokenizer.json"), TOKENIZER_DIGEST, "tokenizer")
    options = ort.SessionOptions()
    options.intra_op_num_threads = 2
    options.inter_op_num_threads = 1
    session = ort.InferenceSession(model, options, providers=["CPUExecutionProvider"])
    return Encoder(session, Tokenizer.from_file(tokenizer))


def texts_from(body):
    payload = json.loads(body)
    texts = payload.get("texts") if isinstance(payload, dict) else None
    if not isinstance(texts, list) or not 0 < len(texts) <= MAX_TEXTS:
        raise ValueError("texts must be a non-empty list")
    if not all(isinstance(text, str) and text.strip() and len(text) <= MAX_TEXT_CHARS for text in texts):
        raise ValueError("each text must be a short non-empty string")
    return [" ".join(text.split()) for text in texts]


class Handler(BaseHTTPRequestHandler):
    def setup(self):
        self.request.settimeout(5)
        super().setup()

    def log_message(self, format, *args):
        # Request lines carry no text, but keep the log free of client details.
        pass

    def do_POST(self):
        prefix = PREFIXES.get(self.path)
        if prefix is None:
            self.send_error(404)
            return
        try:
            length = int(self.headers["Content-Length"] or "0")
            if not 0 < length <= MAX_BYTES or self.headers.get_content_type() != "application/json":
                self.send_error(400)
                return
            texts = texts_from(self.rfile.read(length))
            embeddings = self.server.encoder.encode(texts, prefix)
        except (ValueError, UnicodeDecodeError, OSError, socket.timeout):
            self.send_error(422)
            return
        data = json.dumps({"version": VERSION, "embeddings": embeddings}, allow_nan=False).encode()
        self.send_response(200)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)


class EncoderServer(HTTPServer):
    # Indexing workers and preview turns can arrive while inference is busy.
    request_queue_size = 32


if __name__ == "__main__":
    service = EncoderServer(("0.0.0.0", 8091), Handler)
    service.encoder = load_encoder()
    service.serve_forever()
