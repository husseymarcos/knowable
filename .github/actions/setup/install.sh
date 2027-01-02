#!/usr/bin/env bash
# Puts the restored cache in place, and builds whatever it lacks.
set -euo pipefail

bundler=$(tail -1 Gemfile.lock | tr -d ' ')
libvips=/usr/lib/$(uname -m)-linux-gnu/libvips.so.42
mkdir -p vendor/ci

# dpkg spends up to 13 seconds reading its database and running ldconfig on a
# fresh runner. The tests only need the files, in a directory the loader already
# searches. Files the image ships always win over cached ones.
unpack_system_packages() {
  # Read it all first: a truncated archive would leave half a library behind.
  tar -tf vendor/ci/system.tar > /dev/null &&
    sudo tar -C / --skip-old-files -xf vendor/ci/system.tar
}

build_system_packages() {
  local work
  work=$(mktemp -d)
  mkdir -p "$work/debs/partial" "$work/root"
  sudo apt-get update -qq
  sudo apt-get install --download-only --no-install-recommends -y -qq -o Dir::Cache::archives="$work/debs" libvips poppler-utils
  for deb in "$work"/debs/*.deb; do dpkg-deb -x "$deb" "$work/root"; done
  # No directory entries: unpacking them would reset the modes of /usr and friends.
  (cd "$work/root" && find . ! -type d -print0) |
    tar -C "$work/root" --null --no-recursion -T - --owner=0 --group=0 -cf vendor/ci/system.tar
  sudo rm -rf "$work"
}

system_packages_load() {
  local libraries
  libraries=$(ldd "$libvips" /usr/bin/pdftotext 2>&1) && ! grep -q "not found" <<< "$libraries"
}

# The cache may come from another version of this script (a pull request that adds a
# package), be damaged, or rely on a library the runner image has since dropped.
recipe=$(sha256sum "$0" | cut -d' ' -f1)
if [ "$(cat vendor/ci/recipe 2>/dev/null)" != "$recipe" ] || ! unpack_system_packages || ! system_packages_load; then
  echo "Building the system packages"
  build_system_packages
  unpack_system_packages
  system_packages_load || { echo "libvips or pdftotext still misses a library:"; ldd "$libvips" /usr/bin/pdftotext; exit 1; }
  echo "$recipe" > vendor/ci/recipe
  echo "rebuilt=true" >> "$GITHUB_OUTPUT"
fi

if [ ! -d "vendor/ci/bundler/gems/bundler-$bundler" ]; then
  rm -rf vendor/ci/bundler
  gem install bundler --version "$bundler" --no-document --install-dir vendor/ci/bundler
fi
cp -r vendor/ci/bundler/gems vendor/ci/bundler/specifications "$(ruby -e 'print Gem.dir')/"

mkdir -p .bundle
printf -- '---\nBUNDLE_PATH: "%s"\nBUNDLE_DEPLOYMENT: "true"\n' "$PWD/vendor/bundle" > .bundle/config
bundle check || bundle install --jobs 4
