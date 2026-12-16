#!/bin/bash
set -euo pipefail

compiler_log=${1:?コンパイラの出力を保存したファイルを指定してください}
report=$(mktemp)
trap 'rm -f "$report"' EXIT
status=0

# Swift Testing のマクロを複数の解析ルールで同時に展開すると SourceKit が異常終了するため、プロセスを分ける。
for rule in capture_variable typesafe_array_init unused_declaration unused_import; do
    echo "SwiftLint analyze ($rule)"
    result=0
    swiftlint analyze --strict --only-rule "$rule" --compiler-log-path "$compiler_log" 2>&1 \
        | tee "$report" || result=$?
    # コンパイラ引数が取れないと解析を省略して成功扱いになる場合がある。
    if grep -Eq 'Skipping |[Ee]rror:|[Ww]arning:| in 0 files?\.' "$report" ||
        ! grep -q 'Done analyzing!' "$report"; then
        result=1
    fi
    if (( result != 0 )); then
        echo "error: SwiftLint $rule の解析に失敗しました ($result)" >&2
        status=1
    fi
done
exit "$status"
