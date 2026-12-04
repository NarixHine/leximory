#!/bin/sh
set -eu

if [ "$#" -ne 1 ]; then
    printf 'Usage: %s <iPhone simulator UDID>\n' "$0" >&2
    exit 2
fi

cd "$(dirname "$0")/.."
if [ ! -f Leximory.xcodeproj/project.pbxproj ]; then
    scripts/generate-project.sh
fi

swift test --package-path Core --filter 'ReaderAnnotationProjectionTests|ReadingTests|ArticleAudioTests'
xcodebuild test -project Leximory.xcodeproj -scheme Leximory \
    -destination "platform=iOS Simulator,id=$1" -parallel-testing-enabled NO CODE_SIGNING_ALLOWED=NO \
    -only-testing:LeximoryTests/AnnotationPopoverInteractionTests \
    -only-testing:LeximoryTests/ReadingMenuTests \
    -only-testing:LeximoryUITests/ArticleAudioUITests
