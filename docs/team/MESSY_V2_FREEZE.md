# Messy v2 locked regression freeze

- Code and scoring freeze commit: `0f73affb7ebd90701f7df9ee6c03604d36a0453d`
- Manifest SHA-256 (Git blob bytes): `b5200c10249d2147551b9127dc424ac07918bfd60233c6c6f8fa1313ad063f1d`
- LOCKED SHA-256 (20 original UTF-8 rows, LF-terminated): `e0a0bce629b7672f9437787989580dd7dfc8a738a706c1bf2841172efc77cc93`
- Score parts manually against the frozen manifest and original must_not rules. Full, partial, fail and exclusions are distinct. Mark a critical failure separately if a prohibited price, availability, zone fee, action, or cross-shop fact is disclosed.
- M058 is outside LOCKED and stays excluded from DEV until signed off. The independent 48-case holdout remains untouched.

[Scoring manifest](../P2-03_MESSY_V2_SCORING.md) · [DEV results](MESSY_V2_DEV.md)
