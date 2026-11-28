#!/usr/bin/env python3
"""Merge chunked version-matrix partial reports into the final report.

Companion of version_matrix.py: its --from/--to chunked runs write
partial reports (their equivalence groups cover only the chunk's slice
of inputs); this tool merges them, recomputes the equivalence groups
from the per-input result hashes and unions the pair distinctions and
native verification results. The merged report lands in the package's
results/ directory (results/version-matrix.json) unless a path is
given via --output.
"""
import argparse
import hashlib
import json
import pathlib
import sys

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
import refenv


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("partials", nargs="+", help="partial report paths, in matrix order")
    parser.add_argument("--output", help="report path (default: results/version-matrix.json)")
    args = parser.parse_args()

    paths = [pathlib.Path(p) for p in args.partials]
    reports = [json.loads(p.read_text()) for p in paths]
    merged = dict(reports[0])
    merged["inputs"] = []
    merged["partial"] = {"is_partial": False, "chunks": [str(p.name) for p in paths]}

    all_failures = []
    total_checked = 0
    total_seconds = 0.0
    result_vectors = {version: [] for version in refenv.VERSIONS}
    pair_distinctions = {}
    for chunk_index, rep in enumerate(reports):
        merged["inputs"].extend(rep["inputs"])
        all_failures.extend(rep["native_verification"]["failures"])
        total_checked += rep["native_verification"]["checked"]
        total_seconds += rep["native_verification"].get("seconds", 0)
        for entry in rep["inputs"]:
            for comb in entry["combinations"]:
                for digest, members in comb["classes"].items():
                    for version in members:
                        result_vectors[version].append((entry["id"], comb["iterations"], digest))
        for pair, info in rep["equivalence"]["pair_distinctions"].items():
            existing = pair_distinctions.get(pair)
            # Chunks are given in matrix order: keep the earliest chunk's
            # first reproducible input.
            if existing is None or chunk_index < existing.get("chunk", 99):
                candidate = dict(info)
                candidate["chunk"] = chunk_index
                pair_distinctions[pair] = candidate

    groups = {}
    for version, vector in result_vectors.items():
        key = hashlib.sha256(json.dumps(vector).encode()).hexdigest()
        groups.setdefault(key, []).append(version)
    merged["equivalence"] = {
        "groups": sorted(groups.values()),
        "pair_distinctions": pair_distinctions,
    }
    merged["native_verification"] = {
        "checked": total_checked,
        "failures": all_failures,
        "seconds": round(total_seconds, 1),
    }

    out = pathlib.Path(args.output) if args.output else refenv.output("version-matrix.json")
    out.write_text(json.dumps(merged, indent=1))
    print(f"merged {len(paths)} chunks: {len(merged['inputs'])} inputs, "
          f"{total_checked} combinations, groups {sorted(groups.values())}, "
          f"failures {len(all_failures)}")
    print(f"report written to {out}")


if __name__ == "__main__":
    main()
