#!/bin/bash

# Any commands that should be taken prior to packing up the environment for use.
# This includes disabling binaries for which we want to use the operating system's version rather than conda's version,
# and disabling activate scripts that we don't want modifying our environment.

set -e

# TEMPORARY: replace the bmad/pytao the solver picked with a newer, hand-validated pair.
#
# octave (required, via oct2py) is only built against icu 75 on conda-forge, while every bmad from 20261001.0 on needs
# cairo >=1.18.6, which is only built against icu 78+. The solver therefore settles on bmad 20260726.0 / pytao 1.3.0,
# and pixi has no way to relax a conda package's declared dependencies. The pair below was installed by hand into the
# deployed rhel7_devel environment (icu 75.1, cairo 1.18.4, pango 1.56.4) on 2026-12-03 and checked there: libtao.so
# has no undefined symbols and Tao plots to both the X window and a PostScript file.
#
# The packages are installed from exact, checksum-verified files without a dependency solve, so the published
# pixi.lock will still list the versions the solver picked. This is skipped by itself once the solver picks a bmad at
# least this new. Remove it once conda-forge/octave-feedstock is rebuilt for icu 78 (PR #164 there).
FORCED_BMAD_VERSION="20261110.0"
FORCED_PACKAGES=(
  "https://conda.anaconda.org/conda-forge/linux-64/bmad-20261110.0-nompi_h5cdbc35_100.conda 3d159d945fe46d2b99c97db5696c05d3474c427913b5a1ff32fa2e255bb87014"
  "https://conda.anaconda.org/conda-forge/noarch/pytao-1.4.1-pyhd8ed1ab_0.conda c6acd3884a215d7c7d236dae23199c006b05a791feaf8ccc59505552cccdf7db"
)
if [[ "$CONDA_PREFIX" == */rhel7_devel/.pixi/envs/default ]]; then
  bmad_record="$(find "$CONDA_PREFIX/conda-meta" -maxdepth 1 -name 'bmad-*.json' | head -1)"
  solved_bmad_version="$(basename "$bmad_record" | sed -E 's/^bmad-([^-]+)-.*$/\1/')"
  oldest="$(printf '%s\n' "$solved_bmad_version" "$FORCED_BMAD_VERSION" | sort -V | head -1)"
  if [[ -n "$bmad_record" && "$solved_bmad_version" != "$FORCED_BMAD_VERSION" && "$oldest" == "$solved_bmad_version" ]]; then
    echo "Solver picked bmad $solved_bmad_version; replacing bmad/pytao with the validated $FORCED_BMAD_VERSION pair..."
    forced_dir="$(mktemp -d)"
    forced_files=()
    for entry in "${FORCED_PACKAGES[@]}"; do
      read -r url sha256 <<< "$entry"
      curl --fail --silent --show-error --location --output "$forced_dir/$(basename "$url")" "$url"
      echo "$sha256  $forced_dir/$(basename "$url")" | sha256sum --check --quiet
      forced_files+=("$forced_dir/$(basename "$url")")
    done
    # Installing from local files skips the solver. The package cache is kept out of the base conda install, which
    # the build job's uid cannot write to.
    CONDA_PKGS_DIRS="$forced_dir/pkgs" conda install --prefix "$CONDA_PREFIX" --offline --yes "${forced_files[@]}"
    rm -rf "$forced_dir"
  else
    echo "Solver picked bmad ${solved_bmad_version:-<none>}; not forcing bmad/pytao"
  fi
fi

# Ensure any dbus commands are run using the version that comes with the operating system
echo "Disabling conda dbus binaries..."
for bin in $(find "$CONDA_PREFIX/bin" -name 'dbus-*' -o -name 'gdbus*' -o -name 'qdbus*'); do
  echo "Renaming $bin -> $bin.donotuse"
  mv "$bin" "$bin.donotuse"
done

# Ensure the conda environment does not modify our EPICS environment variable setup, or our C and C++ build tools
echo "Disabling conda activate scripts we don't want to use..."
ACTIVATE_SCRIPTS=(
  "activate-binutils_linux-64.sh"
  "activate-gcc_linux-64.sh"
  "activate-gxx_linux-64.sh"
  "epics-base_activate.sh"
)

for script in "${ACTIVATE_SCRIPTS[@]}"; do
  if [ -f "$CONDA_PREFIX/etc/conda/activate.d/$script" ]; then
    echo "Renaming $CONDA_PREFIX/etc/conda/activate.d/$script -> $CONDA_PREFIX/etc/conda/activate.d/$script.donotuse"
    mv "$CONDA_PREFIX/etc/conda/activate.d/$script" "$CONDA_PREFIX/etc/conda/activate.d/$script.donotuse"
  fi
done

echo "pre conda-pack setup complete"
