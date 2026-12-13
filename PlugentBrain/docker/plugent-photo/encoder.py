import hashlib
import io
import json
import os
import socket
from http.server import BaseHTTPRequestHandler, HTTPServer

import numpy as np
import onnxruntime as ort
from PIL import Image, ImageStat, UnidentifiedImageError

VERSION = "clip-vit-b32-e8518f8b-center-white-v3"
MODEL_DIGEST = "e8518f8b64e5abdd0bdb44e336a4e1367f48803c5a60462baea32dc0d18a2fd7"
MAX_BYTES = 5 * 1024 * 1024
SIZE = 224
MIN_CHANNEL_STDDEV = 0.5
BALANCE_SAMPLE_SIZE = 48
BALANCE_MIN_GAIN = 0.88
BALANCE_MAX_GAIN = 1.16
DETAIL_CROP_FRACTION = 0.65
BALANCED_CROP_FRACTION = 0.75
MEAN = np.array([0.48145466, 0.4578275, 0.40821073], dtype=np.float32)
STD = np.array([0.26862954, 0.26130258, 0.27577711], dtype=np.float32)
Image.MAX_IMAGE_PIXELS = 12_000_000


def load_model():
    ort.disable_telemetry_events()
    filename = os.environ.get("PLUGENT_PHOTO_MODEL", "/model/vision_model.onnx")
    with open(filename, "rb") as model:
        if hashlib.file_digest(model, "sha256").hexdigest() != MODEL_DIGEST:
            raise ValueError("Unexpected photo model checksum")
    options = ort.SessionOptions()
    options.intra_op_num_threads = 2
    options.inter_op_num_threads = 1
    return ort.InferenceSession(filename, options, providers=["CPUExecutionProvider"])


def image_for(body):
    with Image.open(io.BytesIO(body), formats=["WEBP"]) as image:
        if image.width * image.height > Image.MAX_IMAGE_PIXELS or image.n_frames != 1:
            raise ValueError("Unsupported image dimensions or frame count")
        if image.mode == "RGBA":
            background = Image.new("RGBA", image.size, "white")
            return Image.alpha_composite(background, image).convert("RGB")
        return image.convert("RGB")


def embed(image, box, model):
    resized = image.resize((SIZE, SIZE), Image.Resampling.BICUBIC, box=box)
    pixels = (np.asarray(resized, dtype=np.float32) / 255 - MEAN) / STD
    vector = model.run(["image_embeds"], {"pixel_values": pixels.transpose(2, 0, 1)[None]})[0][0]
    return (vector / np.linalg.norm(vector)).tolist()


def center_box(image):
    width, height = image.size
    side = min(width, height)
    left = (width - side) / 2
    top = (height - side) / 2
    return left, top, left + side, top + side


def encode(body, model):
    image = image_for(body)
    box = center_box(image)
    if not has_content(image, box):
        raise ValueError("No visible reference content")
    return embed(image, box, model)


def balance_channels(image):
    sample = image.resize((BALANCE_SAMPLE_SIZE, BALANCE_SAMPLE_SIZE), Image.Resampling.BICUBIC)
    means = np.asarray(sample, dtype=np.float32).mean(axis=(0, 1))
    gains = np.clip(means.mean() / np.maximum(means, 1), BALANCE_MIN_GAIN, BALANCE_MAX_GAIN)
    lookup = [min(255, round(value * float(gain))) for gain in gains for value in range(256)]
    return image.point(lookup)


def has_content(image, box):
    # Sparse codec outliers must not make a flat background look informative.
    return any(value > MIN_CHANNEL_STDDEV for value in ImageStat.Stat(image.crop(box)).stddev)


def encode_query(body, model, balanced=False):
    image = image_for(body)
    width, height = image.size
    if not has_content(image, (0, 0, width, height)):
        return []
    if balanced:
        image = balance_channels(image)
    crop_fraction = BALANCED_CROP_FRACTION if balanced else DETAIL_CROP_FRACTION
    side = max(1, round(min(width, height) * crop_fraction))
    boxes = [center_box(image)]
    for y in (0, 0.5, 1):
        for x in (0, 0.5, 1):
            left, top = round((width - side) * x), round((height - side) * y)
            boxes.append((left, top, left + side, top + side))
    return [embed(image, box, model) for box in dict.fromkeys(boxes) if has_content(image, box)]


class Handler(BaseHTTPRequestHandler):
    def setup(self):
        self.request.settimeout(5)
        super().setup()

    def do_POST(self):
        if self.path not in ("/embed", "/embed/query", "/embed/query/balanced"):
            self.send_error(404)
            return
        try:
            length = int(self.headers["Content-Length"] or "0")
            if not 0 < length <= MAX_BYTES or self.headers.get_content_type() != "image/webp":
                self.send_error(400)
                return
            body = self.rfile.read(length)
            if self.path == "/embed":
                result = {"embedding": encode(body, self.server.model)}
            else:
                result = {"embeddings": encode_query(body, self.server.model, balanced=self.path.endswith("/balanced"))}
        except (ValueError, OSError, socket.timeout, Image.DecompressionBombError, UnidentifiedImageError):
            self.send_error(422)
            return
        data = json.dumps({"version": VERSION, **result}, allow_nan=False).encode()
        self.send_response(200)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)


class EncoderServer(HTTPServer):
    # Ten Sidekiq clients can arrive while inference is busy. The default five
    # pending connections cause connect timeouts and amplify indexing retries.
    request_queue_size = 32


if __name__ == "__main__":
    service = EncoderServer(("0.0.0.0", 8090), Handler)
    service.model = load_model()
    service.serve_forever()
