"""Run fmt check, check, build, and test for one MoonBit target."""
import argparse
from common import run


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--target", choices=["native", "js", "wasm-gc"], required=True)
    args = parser.parse_args()
    run(["moon", "fmt", "--check"], target=args.target)
    for command in ("check", "build", "test"):
        run(["moon", command, "--target", args.target, "--deny-warn"], target=args.target)
    run(["moon", "test", "--target", args.target, "--release", "--deny-warn"], target=args.target)


if __name__ == "__main__":
    main()
