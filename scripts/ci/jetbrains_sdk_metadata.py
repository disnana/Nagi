"""Read the IDE descriptors recorded by the successful test and verifier tasks."""

import json
from pathlib import Path


def recorded_paths(record):
    if not record.is_file():
        raise ValueError(f"missing IDE task evidence: {record}")
    paths = [Path(line) for line in record.read_text(encoding="utf-8").splitlines()]
    if not paths or any(
        not path.is_absolute() or path.name != "product-info.json" or not path.is_file()
        for path in paths
    ):
        raise ValueError(f"invalid IDE task evidence: {record}")
    return paths


def read_descriptor(path, product):
    raw = path.read_bytes()
    descriptor = json.loads(raw)
    if not isinstance(descriptor, dict) or any(
        not isinstance(descriptor.get(field), str) or not descriptor[field]
        for field in ("version", "buildNumber", "productCode")
    ):
        raise ValueError(f"incomplete product-info.json: {path}")
    if descriptor["productCode"] != product:
        raise ValueError(f"unexpected product code in product-info.json: {path}")
    return raw, descriptor


def select_tested_sdk(metadata, product):
    tested = recorded_paths(metadata / "test-product-info.paths")
    verified = recorded_paths(metadata / "verifier-product-info.paths")
    if len(tested) != 1:
        raise ValueError("expected exactly one IDE distribution used by test")
    source = tested[0]
    raw, descriptor = read_descriptor(source, product)
    verifier_descriptors = [read_descriptor(path, product)[0] for path in verified]
    if raw not in verifier_descriptors:
        raise ValueError("tested IDE product-info.json does not match any verified IDE")
    return source, descriptor
