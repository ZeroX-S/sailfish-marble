#!/usr/bin/env python3
"""Preserve Go GC controls in Soong's clean-environment builder invocation."""

import argparse
from pathlib import Path


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("android_root", type=Path)
    args = parser.parse_args()
    source = args.android_root / "build/soong/ui/build/soong.go"
    code = source.read_text()
    anchor = "\tinvocationEnv := make(map[string]string)\n"
    addition = (
        '\tfor _, key := range []string{"GOMEMLIMIT", "GOGC"} {\n'
        "\t\tif value := os.Getenv(key); value != \"\" {\n"
        "\t\t\tinvocationEnv[key] = value\n"
        "\t\t}\n"
        "\t}\n"
    )
    if anchor + addition in code:
        return
    if code.count(anchor) != 1:
        raise SystemExit(f"Cannot uniquely identify the clean Soong environment in {source}")
    source.write_text(code.replace(anchor, anchor + addition, 1))


if __name__ == "__main__":
    main()
