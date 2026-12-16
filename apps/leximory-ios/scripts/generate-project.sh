#!/bin/bash
set -euo pipefail
app_dir="$(cd "$(dirname "$0")/.." && pwd)"
tool_dir="$app_dir/.tools"
tool="$tool_dir/xcodegen/bin/xcodegen"
if [[ ! -x "$tool" ]]; then
    mkdir -p "$tool_dir"
    curl --fail --location --silent --show-error \
        https://github.com/yonaskolb/XcodeGen/releases/download/2.44.1/xcodegen.zip \
        -o "$tool_dir/xcodegen.zip"
    echo 'a2e905fb68446e9bb4008cdfe2e13e3f176d0cbcca828b71770f8e53fca91b73  '"$tool_dir/xcodegen.zip" | shasum -a 256 -c -
    unzip -q "$tool_dir/xcodegen.zip" -d "$tool_dir"
fi
[[ "$($tool --version)" == 'Version: 2.44.1' ]]

# Keep the signing team across regenerations: an explicit DEVELOPMENT_TEAM wins, then the team chosen in Xcode
# in the project being replaced, then the team remembered from an earlier run.
team_file="$app_dir/.development-team"
project_file="$app_dir/Leximory.xcodeproj/project.pbxproj"
team="${DEVELOPMENT_TEAM:-}"
if [[ -z "$team" && -f "$project_file" ]]; then
    team="$(sed -nE 's/.*DEVELOPMENT_TEAM = ([A-Z0-9]{10});.*/\1/p' "$project_file" | head -n 1)"
fi
if [[ -z "$team" && -f "$team_file" ]]; then
    team="$(tr -d '[:space:]' < "$team_file")"
fi
if [[ -n "$team" ]]; then
    echo "$team" > "$team_file"
else
    echo 'No signing team yet: choose one in Xcode once, and later regenerations keep it.'
fi
DEVELOPMENT_TEAM="$team" "$tool" generate --spec "$app_dir/project.yml"

if [[ -f "$app_dir/Package.resolved" ]]; then
    resolution_dir="$app_dir/Leximory.xcodeproj/project.xcworkspace/xcshareddata/swiftpm"
    mkdir -p "$resolution_dir"
    cp "$app_dir/Package.resolved" "$resolution_dir/Package.resolved"
fi
