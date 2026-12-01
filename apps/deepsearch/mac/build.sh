#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../../.." && pwd)
node=${DEEPSEARCH_NODE:-$(command -v node)}
cd "$root"
"$node" -e 'const [major,minor,patch] = process.versions.node.split(".").map(Number); if (!((major === 24 && (minor > 22 || (minor === 22 && patch >= 3))) || (major === 26 && (minor > 13 || (minor === 13 && patch >= 1))) || major > 26)) { console.error("Node ^24.22.3 || >=26.13.1 required"); process.exit(1) }'
if [ "${1:-}" = --build-artifacts ]; then
  if [ -z "${DSH_CLIENT_COMMIT_HASH+x}" ] && [ ! -e .git ]; then
    # Source archives have no commit to record in client build metadata.
    export DSH_CLIENT_COMMIT_HASH=0000000
  fi
  pnpm run build:artifacts
fi
final_app="$root/dist/DeepSearch.app"
staging=$(mktemp -d "${TMPDIR:-/tmp}/deepsearch-package.XXXXXX")
trap 'rm -rf "$staging"' EXIT
app="$staging/DeepSearch.app"
[ -f apps/cli/lib/bin.js ] || { echo "Build apps/cli/lib/bin.js first" >&2; exit 1; }
"$node" apps/deepsearch/mac/stage.mjs "$root/apps/cli" "$staging/cli"
resources="$app/Contents/Resources"
runtime="$resources/runtime"
mkdir -p "$app/Contents/MacOS" "$resources/bin" "$runtime/apps/cli" "$runtime/apps/deepsearch" "$runtime/examples/paper-import" "$runtime/.dsh"
if otool -L "$node" | grep -E '/opt/homebrew|/usr/local|@rpath' >/dev/null; then
  echo "DEEPSEARCH_NODE must name a standalone Node binary without Homebrew dylibs" >&2
  exit 1
fi
cp "$node" "$resources/bin/node"
cp LICENSE THIRD_PARTY_NOTICES.md "$resources/"
cp apps/deepsearch/mac/samples/llm-hallucination.md "$resources/"
"$node" apps/deepsearch/mac/report-view/build.mjs "$resources/report"
node_license="$(dirname "$(dirname "$node")")/LICENSE"
[ -f "$node_license" ] || { echo "Node LICENSE not found: $node_license" >&2; exit 1; }
cp "$node_license" "$resources/NODE-LICENSE"
cp -R "$staging/cli/." "$runtime/apps/cli/"
cp apps/deepsearch/run.mjs apps/deepsearch/*.patch.yml "$runtime/apps/deepsearch/"
mkdir -p "$runtime/apps/deepsearch/library"
cp apps/deepsearch/library/plugin.mjs apps/deepsearch/library/store.mjs "$runtime/apps/deepsearch/library/"
mkdir -p "$runtime/apps/deepsearch/research"
cp apps/deepsearch/research/autonomy.mjs apps/deepsearch/research/experience.mjs \
  apps/deepsearch/research/plugin.mjs apps/deepsearch/research/store.mjs "$runtime/apps/deepsearch/research/"
cp examples/paper-import/prompt.md examples/paper-import/candidates.md "$runtime/examples/paper-import/"
mkdir -p "$runtime/.dsh/skills"
for skill in paper-import paper-search paper-summary paper-analysis paper-relations; do
  cp -R ".dsh/skills/$skill" "$runtime/.dsh/skills/"
done
export CLANG_MODULE_CACHE_PATH="${CLANG_MODULE_CACHE_PATH:-/tmp/deepsearch-clang-cache}"
export SWIFT_MODULECACHE_PATH="${SWIFT_MODULECACHE_PATH:-/tmp/deepsearch-swift-cache}"
swiftc apps/deepsearch/mac/ResearchTopics.swift apps/deepsearch/mac/tests/ResearchTopicsTests.swift \
  -o "$staging/research-topics-tests"
"$staging/research-topics-tests"
"$node" --test apps/deepsearch/mac/tests/build.test.mjs apps/deepsearch/mac/tests/research-context.test.mjs
swiftc apps/deepsearch/mac/DeepSearch.swift apps/deepsearch/mac/ResearchTopics.swift \
  apps/deepsearch/mac/ResearchWorkspace.swift apps/deepsearch/mac/ResearchDecision.swift \
  apps/deepsearch/mac/MarkdownTranscript.swift \
  apps/deepsearch/mac/AuthorLibrary.swift apps/deepsearch/mac/LibrarySupport.swift \
  apps/deepsearch/mac/LibraryBrowser.swift apps/deepsearch/mac/CitationGraphPage.swift \
  -o "$app/Contents/MacOS/DeepSearch" -framework AppKit -framework WebKit
/usr/libexec/PlistBuddy -c 'Add :CFBundleIdentifier string org.coursework.deepsearch' -c 'Add :CFBundleName string DeepSearch' -c 'Add :CFBundleExecutable string DeepSearch' -c 'Add :CFBundlePackageType string APPL' "$app/Contents/Info.plist"
app_real=$(realpath "$app")
find "$app" -type l -print | while IFS= read -r link; do
  resolved=$(realpath "$link") || exit 1
  case "$resolved" in "$app_real"/*) ;; *) echo "External link: $link" >&2; exit 1;; esac
done
DSH_HOME="$staging/check-home" "$resources/bin/node" "$runtime/apps/cli/lib/bin.js" --version
"$node" apps/deepsearch/mac/smoke.mjs "$resources/bin/node" "$runtime" "$staging/smoke-home"
codesign --force --deep --sign - "$app"
codesign --verify --deep --strict "$app"
mkdir -p "$root/dist"
rm -rf "$final_app"
mv "$app" "$final_app"
echo "构建完成：$final_app"
