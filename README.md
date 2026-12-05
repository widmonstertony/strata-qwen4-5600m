# Strata Qwen4 on Radeon Pro 5600M (Windows)

Experimental Windows x64 build of Strata’s `strata-q4-lite` engine for the **Radeon Pro 5600M (`gfx1011`, Navi 12 / RDNA 1)**. Tested on one Intel MacBook Pro running Windows, with an i9-9980HK, 8 GiB VRAM and 32 GiB RAM. This build runs **Qwen4-35B-A3B Compact** with its Q4 PLE table. It uses the upstream Strata v0.2.27 source without engine changes.

## Run the community build

Requirements: Windows x64, a compatible AMD display driver, Python 3.10+ x64, Git, the Microsoft Visual C++ x64 runtime, and about 24 GB free for the required model files (plus ~0.82 GB for the AMD runtime wheel and space for the source). Driver/runtime compatibility on other installations is unverified. This release does not install or change display drivers.

1. Clone this repository. Download the ZIP from [Releases](../../releases) and extract it to `bin` so `bin/strata-q4-lite.exe` exists. Verify the ZIP against the release SHA-256 file.
2. Run the commands below from the repository root. `Get-Dependencies.ps1` verifies hashes and downloads the model files from Strata’s Hugging Face repository and the HIP runtime from AMD. Add `-Mtp` to download the optional draft weights.

```powershell
git clone --depth 1 --branch v0.2.27 https://github.com/Niko1221/Strata.git upstream
git -C upstream rev-parse HEAD
# Expected: 117c554a849ee34b46be7055de552d32fb1aa2b1
python -m pip install -r requirements.txt
.\Get-Dependencies.ps1
.\Run-Qwen4.ps1 -Interactive
```

The interactive launcher loads the engine once and treats each prompt independently. Use `/quit` to exit. To test thinking and MTP, download the draft weights with `.\Get-Dependencies.ps1 -Mtp`, then use `.\Run-Qwen4.ps1 -Interactive -Effort low -Mtp -Tokens 384`. Defaults use a 4K context and a 4.0 GiB expert cache without MTP or 3.5 GiB with it. On a busy desktop, `-VramBudget 2.5` is a tested lower-memory setting. `-Source`, `-Engine`, `-Models`, and `-Python` can point to existing installations.

## Rebuild

Use the same upstream commit, Visual Studio 2022 C++ Build Tools, CMake, Ninja, and a TheRock Windows development layout with device libraries for `gfx1011`. The tested toolchain used the AMD nightly `10.2.0a20260930` with `rocm-sdk-devel`, `rocm-sdk-device-gfx1011`, and Clang 24. The runtime-only wheel fetched by the dependency script is sufficient to run the existing executable, and the full development layout is required to build it.

```powershell
.\Build-Engine.ps1 -RocmRoot 'C:\path\to\_rocm_sdk_devel' -VcVars64 'C:\path\to\vcvars64.bat'
```

The build uses `Q4LITE_HIP=ON`, `Q4LITE_HIP_ARCH=gfx1011`, and vendored Zstandard. Runtime flags disable the newer GPU’s expert matrix path (`STRATA_Q4_MOE_TC=0`) and use a regular writable `runtime-tmp` directory for HIP compilation.

## Local results and limits

- The upstream `q4_moe_test` fixture passed on the 5600M with zero failures. Both ordinary Chinese generation and MTP ran on the full Compact model and PLE table.
- The published ZIP was extracted and smoke-tested on Windows build 26300.10075 with AMD driver `30.0.13045.22003`. The dependency script also extracted and verified the three runtime DLLs from the official AMD wheel in an empty directory.
- On battery, six 128-token runs with a 4.0 GiB expert cache measured 10.50, 10.64, 10.56, 10.88, 10.93, and 10.99 tokens/s; a later check measured 10.98. With 4.5 GiB, three equivalent runs measured 10.91, 10.88, and 10.69 tokens/s.
- A fixed-length MTP comparison produced identical token sequences in the tested cases. MTP was workload-dependent and could be slightly slower. An earlier uninstrumented run dropped to 1.73 tokens/s and the cause was not reproduced.
- These are local measurements on one machine, not the upstream standard benchmark. Long context, vision, different drivers, other `gfx1011` cards, and stock Boot Camp drivers are unverified. A separate telemetry helper, system logs, model weights, and AMD runtime DLLs are outside this release.

## Related work

- [Strata PR #996](https://github.com/Niko1221/Strata/pull/996) and [PR #1142](https://github.com/Niko1221/Strata/pull/1142) proposed enabling `gfx1010` and `gfx1011`; both closed without merge.
- [Strata #2374](https://github.com/Niko1221/Strata/issues/2374) tested Navi 12 on BC-160 cards on Linux. [Strata #3358](https://github.com/Niko1221/Strata/issues/3358) reported HIP virtual-memory issues on that hardware.
- [Ollama #1016](https://github.com/ollama/ollama/issues/1016) tracks AMD GPUs on Intel Macs. This executable is a **Strata** runner and the `.strata` Compact pack does not run as an Ollama model.

Strata and Zstandard notices are included in the release archive. [Upstream source](https://github.com/Niko1221/Strata/tree/117c554a849ee34b46be7055de552d32fb1aa2b1) · [Compact weights and model license](https://huggingface.co/strata-engine/Qwen4-35B-A3B-Strata).
