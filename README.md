# GIVLM: VLM-Enabled GNSS Interference Perception and Understanding

## Overview

This repository provides a simulation and automated annotation
framework for constructing multimodal GNSS interference datasets,
supporting both single-interference and multi-interference scenarios.

## Key Features

- Configurable GNSS interference scenario generation.
- Single-source and multi-source interference simulation.
- Multimodal dataset construction with spectrograms, structured
  labels, receiver context, and dense captions.
- JSR-stratified test set generation.

## Dataset download

[GIVLM Dataset v1.0](https://github.com/newplayerzhl/GIVLM-VLM-Enabled-GNSS-Interference-Perception-and-Understanding/releases/tag/v1.0.0) contains 30,000 STFT spectrograms with structured labels and dense captions. Each ZIP can be used independently.

| Scenes | Samples | Download |
| --- | ---: | --- |
| Single-source interference and interference-free scenes | 15,000 | [GIVLM-Single.zip](https://github.com/newplayerzhl/GIVLM-VLM-Enabled-GNSS-Interference-Perception-and-Understanding/releases/download/v1.0.0/GIVLM-Single.zip) |
| Two or three interference sources | 15,000 | [GIVLM-Multi.zip](https://github.com/newplayerzhl/GIVLM-VLM-Enabled-GNSS-Interference-Perception-and-Understanding/releases/download/v1.0.0/GIVLM-Multi.zip) |

In both JSONL files, `input.image` is relative to the extracted `single/` or `multi/` folder.

## Generate the dataset

In MATLAB with Signal Processing Toolbox installed, set the current folder to the repository root and run the script for the desired split.

| Split | MATLAB script | Output |
| --- | --- | --- |
| Single-interference training | `GNSS_interference_main.m` | `generated/train_single/` |
| Multi-interference training | `GNSS_interference_main__multi.m` | `generated/train_multi/` |
| Single-interference test | `GNSS_interference_main_test.m` | `generated/test_single/` |
| Multi-interference test | `GNSS_interference_main_multi_test.m` | `generated/test_multi/` |

Each output directory contains `views/stft_author_bmp/`, `labels/interference_labels.jsonl`, and `dense_captions.jsonl`. Local runs also create `manifest.mat`, which is omitted from the ZIP downloads.

## Acknowledgments

The GNSS signal generation code comes from [GNSS-matlab](https://github.com/danipascual/GNSS-matlab) by Daniel Pascual and contributors. The [upstream source license](https://github.com/danipascual/GNSS-matlab/blob/master/source/LICENSE) is GPL-3.0-or-later. See [COPYING](COPYING) for the full GPLv3 text.
