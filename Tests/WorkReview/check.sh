#!/bin/zsh
set -eu
cd "${0:A:h}/../.."
mkdir -p build
src=(Sources/*.swift)
src=(${src:#Sources/main.swift})
swiftc "${src[@]}" Tests/WorkReview/main.swift -o build/work-review-check
build/work-review-check "$@"
swiftc "${src[@]}" Tests/ReviewChoices/main.swift -o build/review-check
build/review-check
swiftc "${src[@]}" Tests/Preferences/main.swift -o build/preferences-check
build/preferences-check "$@"
