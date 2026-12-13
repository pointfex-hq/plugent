"""Reproduce the failed public photo benchmark inputs, without scoring or tuning."""

import argparse
import csv
import gzip
import hashlib
import json
import time
import urllib.request
from collections import Counter
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

BASE = 'https://amazon-berkeley-objects.s3.amazonaws.com/'
SEED = 'plugent-c0e0ab83-public-benchmark-v1'
METADATA = {
    'listings/metadata/listings_0.json.gz': 'c5e7723f4a4afa3da4f35c497ab30ac0f8ee5b3e473ec0ffa897511e127e9324',
    'images/metadata/images.csv.gz': '915263ef354d7a5d3503e899e610082f510c0011cccd5b4dc4f4c5efa86ef539',
}


def digest(data):
    return hashlib.sha256(data).hexdigest()


def fetch(destination, remote, limit, expected=None):
    if destination.exists():
        data = destination.read_bytes()
    else:
        with urllib.request.urlopen(BASE + remote, timeout=45) as response:
            data = response.read(limit + 1)
        if not 0 < len(data) <= limit:
            raise ValueError(f'Unexpected download size: {remote}')
        destination.write_bytes(data)
    if not 0 < len(data) <= limit or (expected and digest(data) != expected):
        raise ValueError(f'Invalid cached or downloaded file: {destination.name}')
    return data


def image_ids(product):
    return list(dict.fromkeys([product.get('main_image_id')] + product.get('other_image_id', [])))


def english_title(product):
    return next((row['value'] for row in product.get('item_name', []) if row.get('language_tag') == 'en_US'), None)


def prepare(root):
    root.mkdir(parents=True, exist_ok=True)
    for remote, expected in METADATA.items():
        fetch(root / Path(remote).name, remote, 10_000_000, expected)
    for remote in ['LICENSE-CC-BY-4.0.txt', 'README.md']:
        fetch(root / remote, remote, 100_000)
    with gzip.open(root / 'images.csv.gz', 'rt') as stream:
        images = {row['image_id']: row for row in csv.DictReader(stream)}
    with gzip.open(root / 'listings_0.json.gz', 'rt') as stream:
        products = [json.loads(line) for line in stream]
    products = sorted(
        (product for product in products if english_title(product)),
        key=lambda product: digest((SEED + product['item_id']).encode()),
    )
    positives, negatives, used = [], [], set()
    for product in products:
        ids = image_ids(product)
        if len(ids) < 4 or any(image not in images or image in used for image in ids):
            continue
        positives.append(product)
        used.update(ids)
        if len(positives) == 60:
            break
    for product in products:
        ids = image_ids(product)
        if not ids or any(image in used for image in ids) or product.get('main_image_id') not in images:
            continue
        negatives.append(product)
        used.update(ids)
        if len(negatives) == 120:
            break
    if len(positives) != 60 or len(negatives) != 120:
        raise ValueError('Source cannot reproduce the frozen selection')
    files = {}
    for product in positives:
        for image in image_ids(product)[:4]:
            files[image] = images[image]['path']
    for product in negatives:
        image = product['main_image_id']
        files[image] = images[image]['path']
    (root / 'images').mkdir(exist_ok=True)

    def download(row):
        image, path = row
        destination = root / 'images' / Path(path).name
        for attempt in range(3):
            try:
                data = fetch(destination, 'images/small/' + path, 5_000_000)
                break
            except (OSError, TimeoutError):
                if attempt == 2:
                    raise
                time.sleep(1)
        return image, {
            'file': str(destination.relative_to(root)),
            'source_url': BASE + 'images/small/' + path,
            'sha256': digest(data),
        }

    with ThreadPoolExecutor(max_workers=12) as pool:
        downloaded = dict(pool.map(download, files.items()))
    references = {downloaded[image]['sha256'] for product in positives for image in image_ids(product)[:2]}
    queries = [downloaded[image]['sha256'] for product in positives for image in image_ids(product)[2:4]]
    queries += [downloaded[product['main_image_id']]['sha256'] for product in negatives]
    if len(references) != 120 or len(queries) != 240 or len(set(queries)) != 240 or references.intersection(queries):
        raise ValueError('Duplicate images or reference/query leakage')
    selection = {
        'seed': SEED,
        'scope': 'public catalogue-photo engineering benchmark; not customer-photo validation or independent human approval',
        'source': BASE + 'index.html',
        'source_metadata_sha256': digest((root / 'listings_0.json.gz').read_bytes()),
        'positive_products': positives, 'negative_products': negatives, 'images': downloaded,
        'selection': 'SHA256(seed + product ID) ascending; en_US title; first 60 products with four image IDs; then first 120 disjoint negative product IDs; no model scores used',
        'reference_rule': 'first two original ordered image IDs; next two are queries; no rotations or synthetic query augmentation',
        'thresholds_frozen': {'minimum_similarity': 0.77, 'corroborated': 0.67, 'close_gap': 0.04, 'max_cards': 3},
        'leakage_checks': {'reference_query_byte_disjoint': True, 'unique_query_bytes': 240, 'reference_images': 120},
    }
    data = json.dumps(selection, indent=2, ensure_ascii=False).encode()
    (root / 'selection.json').write_bytes(data)
    (root / 'selection.sha256').write_text(digest(data) + '  selection.json\n')
    attribution = (
        'Data and images: Amazon.com. Dataset: Amazon Berkeley Objects, built by Matthieu Guillaumin, '
        'Thomas Dideriksen, Kenan Deng, Himanshu Arora, Jasmine Collins and Jitendra Malik. '
        f'Source: {BASE}index.html\nLicense: CC BY 4.0, https://creativecommons.org/licenses/by/4.0/ . '
        'Selected official small JPEGs are unchanged; the application normalizes reference uploads to WebP. '
        'No endorsement implied. See README.md and LICENSE-CC-BY-4.0.txt.\n'
    )
    (root / 'ATTRIBUTION.md').write_text(attribution)
    print(json.dumps({
        'selection_sha256': digest(data), 'products': len(positives), 'queries': len(queries),
        'downloaded_images': len(downloaded),
        'types': dict(Counter(product['product_type'][0]['value'] for product in positives)),
    }))


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--output', type=Path, required=True, help='External scratch directory; never the Git checkout')
    args = parser.parse_args()
    destination = args.output.expanduser().resolve()
    if destination.is_relative_to(Path(__file__).resolve().parents[2]):
        parser.error('Keep downloaded public images and metadata outside the Git checkout')
    prepare(destination)
