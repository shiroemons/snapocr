#!/bin/bash
set -euo pipefail

results=${1:?テスト結果の xcresult を指定してください}

# 表示用の百分率は丸められるため、アプリ本体の行数を直接比較する。
xcrun xccov view --report --json "$results" | jq -er '
    [.targets[] | select(.name == "SnapOCR.app")]
    | if length != 1 then error("SnapOCR.app の計測結果を一意に特定できません") else .[0] end
    | if (.executableLines | numbers) > 0 and .coveredLines == .executableLines then
        "\(.name)  \(.coveredLines)/\(.executableLines) (100%)"
      else
        (.files[] | select(.coveredLines != .executableLines)
            | "\(.name)  \(.coveredLines)/\(.executableLines)"),
        error("\(.name)  \(.coveredLines)/\(.executableLines) 全行の実行を確認できません")
      end
'
