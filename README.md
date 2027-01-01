# Basalt Turbo Brilliance

Runtime support for two DavidAU Turbo Brilliance models converted to Basalt packs:

| Model | Hugging Face |
|---|---|
| Qwen4-35B-A3B Turbo Brilliance V2.0 NEO Q6_K, with DFlash2 | [koolara/Qwen4-35B-A3B-Turbo-Brilliance-V2.0-200x-NEO-Q6_K-Basalt](https://huggingface.co/koolara/Qwen4-35B-A3B-Turbo-Brilliance-V2.0-200x-NEO-Q6_K-Basalt) |
| NemoChonk Nano 95B A7B Turbo Heretic IQ3_XXS | [koolara/NemoChonk-Nano-95B-A7B-Turbo-Heretic-IQ3_XXS-Basalt](https://huggingface.co/koolara/NemoChonk-Nano-95B-A7B-Turbo-Heretic-IQ3_XXS-Basalt) |

This repository contains the server patch and launch scripts. The weights, vision projector,
DFlash2 drafter, chat templates and the NemoChonk expert profile live in the two model
repositories above.

## What the patch changes

Basalt-Ampere v0.12.0 drives Mistral 5 and Qwen4 chat with native encoders. The
`--chat-template-file` option is refused for those dialects, so a fine-tune whose
`help` system and Turbo Brilliance modes live in a GGUF chat template cannot activate them.

The patch allows an explicit external Jinja template for the `mistral5` and `qwen4`
dialects and renders it through the existing `serve.frontend.ChatTemplate` layer. It
also wraps bare tool declarations in the OpenAI function envelope expected by DavidAU's
templates. The native encoders remain the default when no template is supplied.

- The engine binary, C++ sources, model weights and profiles are not changed.
- The change is in `serve/server.py` and `serve/models/mistral5.py` only.
- The patch was tested against Basalt-Ampere `ampere-sm86` at commit
  `ac99772114304fcb552c85c8bed71c7d2957ca11` and with the published
  `v0.12.0-ampere.4` Linux build.
- Both models were run with the patch: help, tools, vision and long context.

## Requirements

- NVIDIA Ampere (`sm_86` / `sm_80`) and [Basalt-Ampere](https://github.com/dunkman/Basalt-Ampere),
  version `v0.12.0-ampere.4` or a compatible v0.12.0 checkout.
- Python 3.12 environment from the Basalt-Ampere installation.
- The author tested this configuration on an RTX 3070 Laptop 8 GB with 62 GB RAM,
  CUDA 13.5, driver 620.85.02, Linux x86-64, AVX2.
- The packs are large. Qwen4 Q6_K and NemoChonk IQ3_XXS are separate models; they do not
  fit in memory at the same time on that machine.

## Apply the patch

Stop any running Basalt-Ampere server, then from the Basalt-Ampere source or release
directory:

```sh
git apply --check /path/to/basalt-turbo-brilliance/patches/0001-external-jinja.patch
git apply       /path/to/basalt-turbo-brilliance/patches/0001-external-jinja.patch
```

A release tarball without Git metadata can use:

```sh
patch -p1 < /path/to/basalt-turbo-brilliance/patches/0001-external-jinja.patch
```

Restart the server afterwards. If Basalt-Ampere is updated, reapply the patch or rebase
it on the new `serve/server.py` and `serve/models/mistral5.py`.

## Model layout

The launch scripts expect this layout:

```text
$HOME/models/
├── basalt-ampere/basalt-v0.12.0-ampere.4-linux-x64/
├── qwen4-turbo-q6k/
│   ├── Qwen4-35B-A3B-TBrill-2.0-200x-Q6_K.basalt
│   └── davidau-chat-template.jinja
└── nemochonk-basalt/
    ├── NemoChonk-Turbo-Heretic-IQ3_XXS.basalt
    ├── davidau-chat-template.jinja
    └── profiles/mistral5-28x512.prof
```

Download the two Hugging Face repositories into their directories:

```sh
hf download koolara/Qwen4-35B-A3B-Turbo-Brilliance-V2.0-200x-NEO-Q6_K-Basalt \
  --local-dir "$HOME/models/qwen4-turbo-q6k"
hf download koolara/NemoChonk-Nano-95B-A7B-Turbo-Heretic-IQ3_XXS-Basalt \
  --local-dir "$HOME/models/nemochonk-basalt"
```

Set `BASALT_AMPER_ROOT` if the models live somewhere other than `$HOME/models`, and
`BASALT_HOME` if the Basalt-Ampere installation is elsewhere. The scripts also accept
`BASALT_PACK`, `BASALT_PROFILE`, `BASALT_CHAT_TEMPLATE` and the other `BASALT_*`
variables described in their headers.

## Run

```sh
# Qwen4: 1M context, nvfp4 KV, 131072 resident cells, DFlash2 selected automatically
scripts/start-qwen4-basalt.sh

# NemoChonk: 512K context, host KV, 28x512 expert profile
scripts/start-nemochonk-basalt.sh
```

Stop with the matching script:

```sh
scripts/stop-qwen4-basalt.sh
scripts/stop-nemochonk-basalt.sh
```

Both use port 8100 by default. Only one can run at a time on the tested hardware. The
scripts check the port and tell which server to stop. `BASALT_PORT`, `BASALT_CTX`,
`BASALT_KV`, `BASALT_KV_RESIDENT`, `BASALT_VISION`, `BASALT_UI` and `BASALT_EXTRA_ARGS`
override the defaults. The script messages are in Russian; the variables and commands are
the same for any locale.

Manual Qwen4 launch:

```sh
bin/basalt serve "$HOME/models/qwen4-turbo-q6k/Qwen4-35B-A3B-TBrill-2.0-200x-Q6_K.basalt" \
  --alias qwen4-turbo-q6k --port 8100 \
  --max-context 1048576 --kv nvfp4 --kv-resident 131072 \
  --ple-io direct --vision dynamic \
  --expert-profile data/profiles/qwen4exp-40x256.prof \
  --chat-template-file "$HOME/models/qwen4-turbo-q6k/davidau-chat-template.jinja"
```

Manual NemoChonk launch:

```sh
bin/basalt serve "$HOME/models/nemochonk-basalt/NemoChonk-Turbo-Heretic-IQ3_XXS.basalt" \
  --alias nemochonk-basalt-iq3xxs --port 8100 \
  --max-context 524288 --kv-resident host --vision dynamic \
  --expert-profile "$HOME/models/nemochonk-basalt/profiles/mistral5-28x512.prof" \
  --chat-template-file "$HOME/models/nemochonk-basalt/davidau-chat-template.jinja"
```

The exact `basalt` program lives under the installed Basalt-Ampere directory, for
example `$HOME/models/basalt-ampere/basalt-v0.12.0-ampere.4-linux-x64/bin/basalt`.

## Model notes

### Qwen4

- Source: DavidAU's Qwen4 Q6_K GGUF and BF16 vision projector, converted to `.basalt`
  with Basalt-Ampere. RadixArk's DFlash2 drafter is embedded as the `dflash2` section.
- 40 main layers, 256 experts, 8 active; 1 048 576-token context.
- The GGUF's next-n (MTP) layer was dropped by the converter; MTP is not present.
- 1M context on 8 GB VRAM used `--kv nvfp4 --kv-resident 131072`. A full
  1 000 037-token prompt completed in 905 seconds; the engine reports 1 048 576 KV cells
  fit. With `--kv int8`, capacity was about 786 176 tokens on the same machine.
- Help with DFlash2: 58.7 s for a 5 632-token answer, 72% draft acceptance, about
  100 tokens/s on this hardware. Pi help and `read` tool calls worked.
- DavidAU's `TOOL CALLING` section recommends temperature 0.6–0.7 and a medium/high
  reasoning mode. The author's Pi configuration uses `temperature: 0.6`; the server
  default remains 1.0 for clients that do not send a temperature.

### NemoChonk

- Source: DavidAU's NemoChonk IQ3_XXS GGUF and Heretic BF16 vision projector, converted
  to `.basalt`. The routed experts are preserved; dense Q5_K/Q6_K/Q8_0 tensors are
  transcoded to MXFP8/BF16, with the caveat that this is not an increase in precision.
- 28 expert layers, no MTP layer; 512K context; custom 28x512 expert profile.
- The vision projector is included in the pack.
- Help with the external template and patched server: 17 715 bytes without tools and
  16 476 bytes with the `read` tool; image test returned `BASALT VISION OK 2027`.
- Basalt-Ampere uses `--kv-resident host` and the 28x512 profile to fit 512K on 8 GB.

## Fork or upstream?

This is a companion repository, not a fork of Basalt-Ampere. The server change is small
and applies cleanly to the current `ampere-sm86` source. The intended path is a pull
request to `dunkman/Basalt-Ampere`; a permanent fork would only be needed if the change
is rejected or if independent patched builds have to be maintained. GitHub requires a
fork-to-branch for a pull request, but that is not a separate long-lived engine fork.

The model packs are published separately on Hugging Face. They are not stored in Git.

## Licenses and credits

- The code and patches in this repository are MIT licensed. See `LICENSE`.
- The server patch is a modification of Basalt-Ampere, MIT, Copyright (c) 2026 Jesús
  Gulfo. The original notice is in `LICENSES/Basalt-Ampere-MIT.txt`.
- The Qwen4 pack is based on `Qwen/Qwen4-35B-A3B`, DavidAU's Turbo Brilliance fine-tune
  and RadixArk's DFlash2 drafter, all Apache-2.0. See the model repository for the
  weights and licenses.
- The NemoChonk pack is based on `mistralai/NemoChonk-Nano-95B-A7B-Preview`,
  `synthetic0x/NemoChonk-Nano-95B-A7B-Heretic` and DavidAU's Turbo Brilliance
  fine-tune, under the Mistral 5 Ecosystem Open-Weight License. That license permits
  redistribution and derivative works, but requires a separate commercial license for
  Model-as-a-Service offerings and for organizations above $1B annual revenue over any
  12 months. See the model repository for the full text.

Credits: DavidAU (Turbo Brilliance fine-tunes and chat templates), Qwen (Qwen4),
Mistral AI and NVIDIA (NemoChonk base), synthetic0x (Heretic fine-tune), RadixArk
(DFlash2), and the Basalt-Ampere, Basalt-Ada and Basalt authors.

These are independent conversions. They are not official releases from DavidAU, Qwen,
Mistral, RadixArk or the Basalt maintainers.
