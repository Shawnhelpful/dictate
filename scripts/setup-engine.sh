#!/bin/bash
# Installs what the app needs to turn speech into text on this Mac: its own Python 3.12 with PyTorch in ~/.dictate-python,
# and Cohere Transcribe 2.0, a free speech model from Hugging Face (Apache 2.0, 4.3 GB), in
# ~/Library/Application Support/Dictate/engine. The app carries this script and runs it the first time it is opened.
# Safe to run again: it carries on where it stopped. After this the app never needs the internet.
# Prints "STEP tools", "STEP model" and "STEP done" for the app's progress bar. DICTATE_HOME puts it all elsewhere, for testing.
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
NEEDS="$HERE/requirements.txt"; [ -f "$NEEDS" ] || NEEDS="$HERE/../engine/requirements.txt"
HOME_DIR="${DICTATE_HOME:-$HOME}"
MODEL="$HOME_DIR/Library/Application Support/Dictate/engine/models/large"
# micromamba breaks on the space in "Application Support", so Python itself lives in a folder without one.
ENV="$HOME_DIR/.dictate-python"
PY="$ENV/root/envs/dictate/bin/python"
export PYTHONNOUSERSITE=1 PIP_CONFIG_FILE=/dev/null PIP_DISABLE_PIP_VERSION_CHECK=1
unset PYTHONPATH PYTHONHOME || true

[ "$(uname -m)" = arm64 ] || { echo "PROBLEM Dictate needs a Mac with an Apple chip (M1 or newer)."; exit 1; }
if [ ! -f "$MODEL/.complete" ]; then
	mkdir -p "$MODEL" "$ENV"
	have=$(du -sk "$MODEL" "$ENV" | awk '{s+=$1} END {print s}')
	free=$(df -k "$HOME_DIR" | awk 'NR==2 {print $4}')
	[ $((have + free)) -gt 8000000 ] || { echo "PROBLEM Dictate needs about 8 GB of free space on this Mac."; exit 1; }
fi

echo "STEP tools"
if ! "$PY" -c 'import torch, torchaudio, transformers, soundfile' 2>/dev/null; then
	mkdir -p "$ENV/bin"
	if [ ! -x "$ENV/bin/micromamba" ]; then
		curl -fLsS --retry 5 -o "$ENV/micromamba.tar.bz2" "https://micro.mamba.pm/api/micromamba/osx-arm64/latest"
		tar -xjf "$ENV/micromamba.tar.bz2" -C "$ENV" bin/micromamba
		rm "$ENV/micromamba.tar.bz2"
	fi
	if ! "$PY" -m pip --version >/dev/null 2>&1; then
		rm -rf "$ENV/root/envs/dictate"
		"$ENV/bin/micromamba" create -y -q --no-rc -r "$ENV/root" -n dictate -c conda-forge python=3.12 pip
	fi
	"$PY" -m pip install -q --no-cache-dir --only-binary :all: --retries 10 -r "$NEEDS"
	"$PY" -c 'import torch, torchaudio, transformers, soundfile'
fi

echo "STEP model"
if [ ! -f "$MODEL/.complete" ]; then
	# One exact version of the model, the one the app was tested with.
	FROM="https://huggingface.co/CohereLabs/cohere-transcribe-2.0/resolve/e7a14c47621a0b2f905fe22e42f601ac0e218201"
	SUM=fa297096a0ca09110b7d21c89a8987ed5e8bfbd377809221dd45f0da11319e30
	mkdir -p "$MODEL/alignment_tokenizer"
	for f in config.json generation_config.json processor_config.json special_tokens_map.json tokenizer.json tokenizer_config.json \
		chat_template.jinja alignment_tokenizer/tokenizer.json alignment_tokenizer/tokenizer_config.json; do
		curl -fLsS --retry 5 -o "$MODEL/$f" "$FROM/$f"
	done
	if [ ! -f "$MODEL/model.safetensors" ]; then
		# Drops are picked up where they stopped; a stalled connection counts as a drop.
		for try in 1 2 3 4 5 6 7 8 9 10; do
			curl -fLsS -C - --speed-limit 1000 --speed-time 30 -o "$MODEL/model.part" "$FROM/model.safetensors" && break
			[ "$(stat -f %z "$MODEL/model.part" 2>/dev/null || echo 0)" = 4294823566 ] && break
			[ $try = 10 ] && exit 1
			sleep 3
		done
		if [ "$(shasum -a 256 "$MODEL/model.part" | cut -c1-64)" != $SUM ]; then
			rm "$MODEL/model.part"
			echo "PROBLEM The download was damaged. Please try again."
			exit 1
		fi
		mv "$MODEL/model.part" "$MODEL/model.safetensors"
	fi
	touch "$MODEL/.complete"
fi
echo "STEP done"
