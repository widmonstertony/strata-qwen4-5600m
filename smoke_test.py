import argparse
import os
from pathlib import Path
import subprocess
import sys
import time


def main():
    parser = argparse.ArgumentParser(description="Run a Chinese inference test with Strata Qwen4 Compact.")
    parser.add_argument("--source", type=Path, required=True)
    parser.add_argument("--engine", type=Path, required=True)
    parser.add_argument("--models", type=Path, required=True)
    parser.add_argument("--hip-bin", type=Path, required=True)
    parser.add_argument("--hip-temp", type=Path, required=True)
    parser.add_argument("--vram-budget", type=float, default=2.5)
    parser.add_argument("--tokens", type=int, default=16)
    parser.add_argument("--prompt", help="Use a custom prompt instead of the arithmetic smoke test.")
    parser.add_argument("--effort", choices=("off", "low", "high", "xhigh"), default="off")
    parser.add_argument("--mtp", action="store_true", help="Compare greedy decoding with the MTP sidecar.")
    parser.add_argument("--spec", type=int, choices=(1, 2, 3), default=2)
    parser.add_argument("--sample", action="store_true", help="Use live decoding with the model's sampling settings and stop tokens.")
    parser.add_argument("--interactive", action="store_true", help="Keep the model loaded for successive independent prompts.")
    parser.add_argument("--repeat", type=int, default=1)
    args = parser.parse_args()

    sys.path.insert(0, str(args.source / "terminal"))
    sys.path.insert(0, str(args.source / "terminal" / "tools"))
    from serve.frontend import ChatTemplate
    from strata_tokenizer import Tokenizer

    tokenizer_dir = args.models / "tokenizer"
    tokenizer = Tokenizer.from_hf(tokenizer_dir / "tokenizer.json", pre="qwen35")
    template = ChatTemplate(tokenizer_dir / "chat_template.jinja")
    def encode_prompt(text):
        prompt = template.render([{"role": "user", "content": text}], reasoning_effort=args.effort)
        return tokenizer.encode(prompt, parse_special=True)

    ids = encode_prompt(args.prompt or "一加一等于几？请只回答数字。") if args.prompt or not args.interactive else None
    env = os.environ.copy()
    env["PATH"] = str(args.hip_bin) + os.pathsep + env.get("PATH", "")
    env["TEMP"] = env["TMP"] = str(args.hip_temp)
    env["STRATA_Q4_MOE_TC"] = "0"
    command = [
        str(args.engine),
        "--model", str(args.models / "Qwen4-35B-A3B-Compact.strata"),
        "--ple-gguf", str(args.models / "Qwen4-35B-A3B-PLE-Q4.gguf"),
        "--elastic", "off",
        "--vram-budget", str(args.vram_budget),
        "--max-ctx", "4096",
        "--chunk", "64",
    ]
    if args.mtp:
        command += ["--mtp", str(args.models / "Qwen4-35B-A3B-MTP.strata"), "--spec", str(args.spec)]
    if ids is not None:
        print(f"Prompt tokens: {len(ids)}", flush=True)
    if args.sample or args.interactive:
        return run_sampled(command, env, args, tokenizer, prompt_requests(args, ids, encode_prompt))

    command += ["--ids", ",".join(map(str, ids)), "--gen", str(args.tokens)]
    with subprocess.Popen(command, env=env, stdout=subprocess.PIPE, text=True, errors="replace") as engine:
        assert engine.stdout is not None
        output_ids = None
        for line in engine.stdout:
            if line.startswith("ids:"):
                output_ids = [int(value) for value in line.removeprefix("ids:").split()]
                continue
            print(line, end="", flush=True)
        exit_code = engine.wait()
        if exit_code and not (args.mtp and exit_code == 3 and output_ids):
            return exit_code

    if not output_ids:
        raise RuntimeError("The engine produced no tokens.")
    answer = print_answer(tokenizer, output_ids, args.effort)
    if args.prompt is None and args.effort == "off" and answer not in {"2", "２"}:
        raise RuntimeError("The answer did not match the smoke-test expectation.")
    return exit_code


def print_answer(tokenizer, output_ids, effort):
    end = next((i for i, token in enumerate(output_ids) if token in (248044, 248046)), len(output_ids))
    answer_start = 0
    if effort != "off":
        think_end = next((i for i, token in enumerate(output_ids[:end]) if token == 248069), None)
        if think_end is None:
            print(f"No final answer within {end} tokens.", flush=True)
            return None
        answer_start = think_end + 1
        print(f"Thinking tokens: {think_end}", flush=True)
    answer = tokenizer.decode(output_ids[answer_start:end]).strip()
    print(f"Answer tokens before EOS: {end}", flush=True)
    print(f"Answer: {answer}", flush=True)
    return answer


def prompt_requests(args, initial_ids, encode_prompt):
    if initial_ids is not None:
        yield from ((initial_ids, 42 + run) for run in range(args.repeat))
    while args.interactive:
        try:
            text = input("\n问题（/quit 退出）> ").strip()
        except EOFError:
            return
        if text == "/quit":
            return
        if text:
            yield encode_prompt(text), 42


def run_sampled(command, env, args, tokenizer, requests):
    with subprocess.Popen(command + ["--serve"], env=env, stdin=subprocess.PIPE,
                          stdout=subprocess.PIPE, text=True, errors="replace", bufsize=1) as engine:
        assert engine.stdin is not None and engine.stdout is not None
        try:
            for line in engine.stdout:
                print(line, end="", flush=True)
                if line.startswith("READY "):
                    break
            else:
                raise RuntimeError("The engine stopped before it was ready.")

            temperature, top_p, penalty = (0.7, 0.8, 1.5) if args.effort == "off" else (1.0, 0.95, 0.0)
            for ids, seed in requests:
                if len(ids) >= 4096:
                    print("问题超过 4096-token 上下文，请缩短后再试。", flush=True)
                    if args.interactive:
                        continue
                    return 2
                encoded = ",".join(map(str, ids))
                output = []
                last_token_at = None
                slowest_gap = 0.0
                stalls = 0
                max_new = min(args.tokens, 4096 - len(ids))
                engine.stdin.write(f"GEN {max_new} temperature={temperature} top_p={top_p} top_k=20 "
                                   f"penalty_present={penalty} seed={seed} {encoded}\n")
                engine.stdin.flush()
                for line in engine.stdout:
                    if line.startswith("T "):
                        now = time.monotonic()
                        if last_token_at is not None:
                            gap = now - last_token_at
                            slowest_gap = max(slowest_gap, gap)
                            stalls += gap >= 0.5
                        last_token_at = now
                        output.append(int(line.split()[1]))
                    elif line.startswith("ERR "):
                        raise RuntimeError(line.strip())
                    else:
                        print(line, end="", flush=True)
                        if line.startswith("DONE "):
                            if line.split()[5] not in {"stop", "length"}:
                                raise RuntimeError(line.strip())
                            break
                else:
                    raise RuntimeError("The engine stopped before finishing its response.")
                if stalls:
                    print(f"Decode stalls: {stalls} token gaps ≥ 0.5 s (longest {slowest_gap:.2f} s).", flush=True)
                print_answer(tokenizer, output, args.effort)
        finally:
            if engine.poll() is None:
                try:
                    engine.stdin.write("QUIT\n")
                    engine.stdin.flush()
                except BrokenPipeError:
                    pass
        return engine.wait(timeout=30)


if __name__ == "__main__":
    sys.exit(main())
