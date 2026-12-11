import io
import socket
import unittest
from unittest.mock import Mock

import numpy as np
from PIL import Image, ImageDraw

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


class EncoderQueryContentTest(unittest.TestCase):
    def webp(self, image):
        output = io.BytesIO()
        image.save(output, format="WEBP", lossless=True, exact=True)
        return output.getvalue()

    def model(self):
        model = Mock()
        model.run.return_value = [np.ones((1, 512), dtype=np.float32)]
        return model

    def test_blank_queries_do_not_produce_features_or_run_inference(self):
        for color in ["white", "black", "gray", "red", (0, 0, 0, 0)]:
            mode = "RGBA" if isinstance(color, tuple) else "RGB"
            body = self.webp(Image.new(mode, (300, 300), color))
            for balanced in [False, True]:
                with self.subTest(color=color, balanced=balanced):
                    model = self.model()
                    self.assertEqual(encoder.encode_query(body, model, balanced=balanced), [])
                    model.run.assert_not_called()

    def test_content_is_retained_but_blank_corner_crops_are_not_encoded(self):
        image = Image.new("RGB", (900, 300), "white")
        ImageDraw.Draw(image).rectangle((420, 30, 480, 270), fill="black")
        model = self.model()

        vectors = encoder.encode_query(self.webp(image), model)

        self.assertGreater(len(vectors), 0)
        self.assertLess(len(vectors), 10)
        for call in model.run.call_args_list:
            pixels = call.args[1]["pixel_values"]
            self.assertTrue(np.any(np.ptp(pixels.reshape(3, -1), axis=1) > 0))

    def test_hidden_rgb_is_not_treated_as_visible_product_content(self):
        image = Image.new("RGBA", (300, 300), (255, 0, 0, 0))
        ImageDraw.Draw(image).rectangle((0, 0, 150, 300), fill=(0, 0, 255, 0))
        body = self.webp(image)
        model = self.model()

        self.assertEqual(encoder.image_for(body).getextrema(), ((255, 255),) * 3)
        self.assertEqual(encoder.encode_query(body, model), [])
        model.run.assert_not_called()

    def test_translucent_pixels_are_composited_on_the_same_white_background(self):
        body = self.webp(Image.new("RGBA", (300, 300), (0, 0, 0, 128)))

        self.assertEqual(encoder.image_for(body).getpixel((150, 150)), (127, 127, 127))

    def test_blank_references_cannot_be_indexed_as_product_features(self):
        model = self.model()

        with self.assertRaisesRegex(ValueError, "No visible reference content"):
            encoder.encode(self.webp(Image.new("RGB", (300, 300), "white")), model)

        model.run.assert_not_called()

    def test_sparse_codec_noise_is_not_product_content(self):
        for level in [1, 8]:
            with self.subTest(level=level):
                image = Image.new("RGB", (300, 300), "black")
                ImageDraw.Draw(image).rectangle((0, 0, 299, 0), fill=(level, level, level))
                body = self.webp(image)
                model = self.model()

                self.assertEqual(encoder.encode_query(body, model), [])
                with self.assertRaises(ValueError):
                    encoder.encode(body, model)
                model.run.assert_not_called()

    def test_low_contrast_content_above_codec_noise_is_retained(self):
        image = Image.new("RGB", (300, 300), "black")
        ImageDraw.Draw(image).rectangle((100, 100, 200, 200), fill=(2, 2, 2))
        model = self.model()

        self.assertTrue(encoder.encode_query(self.webp(image), model))
        model.run.assert_called()


if __name__ == "__main__":
    unittest.main()
