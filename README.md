# Strata engine fix for Hermes Agent: prefix checkpoints for the NemoChonk (Mistral 5 Nano) engine

[![Buy Me A Coffee](https://img.buymeacoffee.com/button-api/?text=Buy%20me%20a%20coffee&emoji=%E2%98%95&slug=cybertiron&button_colour=FFDD00&font_colour=000000&font_family=Cookie&outline_colour=000000&coffee_colour=ffffff)](https://buymeacoffee.com/cybertiron)

*Nobody has bought me a coffee yet. Be the first to change that!* ☕

> **Unofficial fork of [Niko1221/Strata](https://github.com/Niko1221/Strata).** It adds one change to Strata's NemoChonk `nc` engine
> (`engine/src/nemochonk`, the `strata-nemochonk` engine that loads GGUF directly). Everything else is upstream Strata, unchanged.
> The original Strata README is in **[README.upstream.md](README.upstream.md)**.

**What it fixes.** You serve Mistral 5 Nano (NemoChonk) with Strata's `nc` engine and drive it with an agent such as
[Hermes Agent](https://github.com/NousResearch/hermes-agent). In a long conversation, every background job used to make the
engine **re-read the whole conversation from token 0**: the memory/skill review, context compression, session-title
generation and retries. With a 186K-token session that is **~155 s of prefill for every such request**. On the same
conversation, the fork brings that down to a few seconds.

Only the NemoChonk `nc` engine needs this. Strata's main engine (Qwen4 and the other families) already has periodic prompt
checkpoints and conversation snapshots.

---

## Why it happened

Mistral 5 Nano is a hybrid model: 32 of its 40 blocks are linear-attention/SSM layers (GDP). These layers keep one running state
that is overwritten with every token, so the cache cannot simply be cut back to an earlier position. To resume from position *X*,
the engine needs a snapshot of that state taken at *X*: a **prefix checkpoint**.

Upstream `nc` kept only **2 checkpoints**, both near the end of the conversation. That breaks in two ways:

1. **Branched requests.** A Hermes background review, a compression pass or a retry shares the conversation up to some point
   and then differs. If no checkpoint sits at or before that point, the engine starts over from 0.
2. **Short unrelated requests.** A 17-token title request arrives between two turns of the main conversation. Its KV rows
   overwrite the main conversation's rows, which invalidates every checkpoint. The next real turn re-reads everything.

The server has a single slot, so Hermes's auxiliary requests always share the cache with the main conversation.

## What the fork changes

All changes are in `engine/src/nemochonk/` (`nc_engine.cu`, `nc_engine.hpp`, `nc_main.cpp`, about 175 lines).

| Flag | Default | What it does |
|---|---|---|
| `--ckpt-stride N` | `8192` | While reading a prompt, also save a checkpoint every N tokens (0 = off). |
| `--ckpt-max N` | auto = `max(32, ctx / stride)` | How many checkpoints to keep in host RAM (≈25 MB each for Mistral 5 Nano). When the limit is reached, the two newest are kept and the checkpoint whose removal leaves the smallest gap is evicted. The rest therefore stay **spread over the whole conversation**, not only at its end. |
| `--kv-stash N` | `32768` | Before a short unrelated request, copy the KV rows it will overwrite (at most N rows) to host RAM, and copy them back afterwards. The main conversation's checkpoints then stay valid. If the copy-back fails, the prefix cache is cleared, so a damaged cache is never reused. 0 = off. |

The defaults are on, so you do not need to pass any flag. The engine logs what it does:

```
[nc] prefix checkpoints: up to 32 (stride 8192, ctx 262144)
[nc] kv-stash: side request (17 prompt tokens) - stashed KV rows 0..53 (0.6 MB) to keep 11 checkpoints up to 69551
[nc] kv-stash: restored KV rows 0..53, 11 checkpoints kept
```

## Measured results

Setup: Mistral 5 Nano Unbound MXFP4 GGUF on the `nc` engine, 2× RTX 3090 (Peer-Direct), 256K context, Strata `serve` +
Hermes Agent, Windows 10. Prefill speed is about 1,200–1,700 tokens/s.

| Case | Upstream | This fork |
|---|---|---|
| Hermes background review after a turn (60K-token conversation) | 41 s, cache read 0 | **6 s**, cache read 60,480 |
| Next turn after a session-title request in between (69.5K tokens) | ~42 s (re-read from 0) | **0.9 s** (68.5K reused) |
| Request that branches at ¾ of a 69.5K conversation | ~42 s | **13 s** (49K reused) |
| Request that branches at ⅓ of a 69.5K conversation | ~42 s | **27 s** (24.5K reused) |

Correctness check: a secret number hidden early in the conversation was recalled correctly after every stash and restore.

Notes:
- The `--ckpt-max` auto value matters only above 256K context. Up to 256K it equals the measured setting (32). Contexts above
  256K were not measured.
- Host RAM cost: about 25 MB per checkpoint, plus the stash (≈11 KB per stashed row, 360 MB at most with the default).

## Build (Windows)

You need Visual Studio 2022 Build Tools (C++), the CUDA toolkit (tested with 13.3), CMake and Ninja.

```bat
git clone https://github.com/Cybertiron/Strata.git
cd Strata
tools\build-nc-windows.bat
```

The result is `build-nemochonk\strata-nemochonk.exe`. The CUDA runtime DLLs are copied next to it.

The default GPU target is `sm_86` (RTX 30xx). Set `NC_CUDA_ARCH=89` for RTX 40xx, `120a` for RTX 50xx, or `all` for upstream's
multi-architecture build.

On Linux, use upstream's standalone build: `cmake -S engine/src/nemochonk -B build-nemochonk -G Ninja -DCMAKE_BUILD_TYPE=Release && cmake --build build-nemochonk -j`.

## Use

Start the engine the same way you start upstream's `strata-nemochonk`, for example as the engine behind Strata's `serve`
(see [docs/NEMOCHONK.md](docs/NEMOCHONK.md)). No extra flags are needed.

To keep the fix when Strata updates, keep the change as a patch outside your Strata checkout. Apply it before you build and
revert it afterwards: `git diff upstream/main -- engine/src/nemochonk > nc-ckpt.patch`, then `git apply` / `git apply -R`. If
`git apply --check` fails after an update, upstream changed the same lines, and the patch needs a rebase.

## Credits and license

Strata is © Niko1221 and the Strata contributors, MIT license ([LICENSE](LICENSE)). This fork's changes are under the same
MIT license. Please support the upstream project too ([README.upstream.md](README.upstream.md#support-strata)).

## ☕ Support

If this fix saved you time, consider [**buying me a coffee**](https://buymeacoffee.com/cybertiron). It fuels more open-source
tooling. Thank you!

