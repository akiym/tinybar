#!/bin/bash
# Mac で swift build → swift test を回し、全ログと失敗の要約を .mac-test/<run>/ に残す。
# 作業ツリーはサンドボックス(Linux)の agent と共有されているので、agent は .mac-test/latest/report.txt を直読できる。
# 使い方: scripts/test-mac.sh [swift test の引数...]   例: scripts/test-mac.sh --filter E2ETests
# 環境変数: TIMEOUT(秒、既定 900)— swift test がこれを超えたらプロセス一覧とスタックを残して落とす
set -uo pipefail
cd "$(dirname "$0")/.."

timeout=${TIMEOUT:-900}
root=.mac-test
stamp=$(date -u +%Y-%m-%dT%H%M%SZ)
run="$root/$stamp"
mkdir -p "$run"
# 相対リンクにして、ホストとサンドボックスでパスが違っても辿れるようにする
ln -sfn "$stamp" "$root/latest"

started=$(date +%s)
{
  echo "started: $(date -u +%Y-%m-%dT%H:%M:%SZ)"
  echo "args: ${*:-<none>}"
  echo "commit: $(git rev-parse --short HEAD 2>/dev/null) $(git log -1 --format=%s 2>/dev/null)"
  echo "dirty:"
  git status --short 2>/dev/null | sed 's/^/  /'
  command -v sw_vers >/dev/null && sw_vers | sed 's/^/  /'
  command -v xcodebuild >/dev/null && xcodebuild -version 2>/dev/null | tr '\n' ' ' | sed 's/^/xcode: /;s/$/\n/'
  swift --version 2>&1 | head -1 | sed 's/^/swift: /'
} > "$run/meta.txt"

# テストも含めて先にビルドし、swift test ではビルドしない(コンパイルエラーとテストの失敗を report で分け、
# TIMEOUT をテストの実行だけに掛けるため)
echo "== swift build --build-tests (log: $run/build.log)"
swift build --build-tests 2>&1 | tee "$run/build.log"
build_status=${PIPESTATUS[0]}

test_status=
if [ "$build_status" -eq 0 ]; then
  echo "== swift test (log: $run/test.log, timeout: ${timeout}s)"
  status_file=$(mktemp)
  wrapper=$(mktemp)
  # 引数をそのまま渡せるよう、実行する 1 行を小さなスクリプトに書いてから疑似端末の下で動かす
  {
    echo '#!/bin/bash'
    # 疑似端末だと色付きと SF Symbols(macOS)になり、report の抜き出しが外れるので両方切る
    printf 'NO_COLOR=1 SWT_SF_SYMBOLS_ENABLED=0 swift test --skip-build --xunit-output %q' "$run/junit.xml"
    for arg in "$@"; do printf ' %q' "$arg"; done
    printf '; echo $? > %q\n' "$status_file"
  } > "$wrapper"
  chmod +x "$wrapper"
  # パイプに書くと swift test の出力がバッファされ、止まったときに最後の数行が出ないまま残る。
  # 疑似端末の下で動かして行ごとに出させる。終了コードはファイルで受け取る(BSD と util-linux で script の引数が違う)。
  # stdin を端末のままにすると script が端末を raw にして、tee の出力が階段状に崩れる
  if [ "$(uname)" = Darwin ]; then
    script -q /dev/null "$wrapper" < /dev/null 2>&1 | perl -pe 'BEGIN { $| = 1 } s/\e\[[0-9;]*[A-Za-z]//g; s/\r$//' | tee "$run/test.log" &
  else
    script -qec "$wrapper" /dev/null < /dev/null 2>&1 | perl -pe 'BEGIN { $| = 1 } s/\e\[[0-9;]*[A-Za-z]//g; s/\r$//' | tee "$run/test.log" &
  fi
  tee_pid=$!

  descendants() {
    local child
    for child in $(pgrep -P "$1" 2>/dev/null || true); do
      echo "$child"
      descendants "$child"
    done
  }

  elapsed=0
  while [ ! -s "$status_file" ] && kill -0 "$tee_pid" 2>/dev/null; do
    if [ "$elapsed" -ge "$timeout" ]; then
      echo "error: swift test did not finish in ${timeout}s; dumping processes and stacks to $run/hang/" >&2
      mkdir -p "$run/hang"
      ps -axo pid,ppid,stat,etime,command > "$run/hang/ps.txt"
      # 親が先に死んで孤児になった e2e の tinybar と結合テストのヘルパーも拾う
      pids=$(printf '%s\n%s\n' "$(descendants $$)" "$(pgrep -f '/\.build/.*/(tinybar|swiftpm-testing-helper|xctest)( |$)' || true)" | grep -v '^$' | sort -un)
      for pid in $pids; do
        ps -o pid,ppid,stat,etime,command -p "$pid" > "$run/hang/$pid.txt" 2>/dev/null || continue
        # 他プロセスのスタックには task_for_pid の権限が要るので、取れなければ ps だけ残す。
        # CI の runner は sudo がパスワード無しで使えるのでそちらで取る
        if command -v sample >/dev/null; then
          if [ "${GITHUB_ACTIONS:-}" = true ]; then
            sudo -n sample "$pid" 2 -file "$run/hang/$pid.sample.txt" >/dev/null 2>&1
          else
            sample "$pid" 2 -file "$run/hang/$pid.sample.txt" >/dev/null 2>&1
          fi
        fi
        # パイプや socket の相手を待って止まっているときの手掛かり
        lsof -p "$pid" > "$run/hang/$pid.lsof.txt" 2>/dev/null || true
      done
      for pid in $pids; do kill -9 "$pid" 2>/dev/null || true; done
      echo "timeout" > "$status_file"
      break
    fi
    sleep 2
    elapsed=$((elapsed + 2))
  done
  wait "$tee_pid" 2>/dev/null || true
  test_status=$(cat "$status_file")
  rm -f "$status_file" "$wrapper"
fi

finished=$(date +%s)

# ---- report.txt: agent が最初に読む要約。失敗の箇所だけを抜き出し、全文は build.log / test.log に任せる
report="$run/report.txt"
write_report() {
  if [ "$build_status" -ne 0 ]; then
    overall="BUILD FAILED (exit $build_status)"
  elif [ "$test_status" = timeout ]; then
    overall="TIMEOUT (${timeout}s)"
  elif [ "$test_status" = 0 ]; then
    overall="PASS"
  elif grep -q ': error:' "$run/test.log" && ! grep -q 'Test run with' "$run/test.log"; then
    overall="TEST BUILD FAILED (exit $test_status)"
  else
    overall="TEST FAILED (exit $test_status)"
  fi
  echo "tinybar test-mac $stamp: $overall ($((finished - started))s)"
  cat "$run/meta.txt"
  echo

  if [ "$build_status" -ne 0 ]; then
    echo "== compile errors (build.log)"
    grep -n -B1 -A3 ': error:' "$run/build.log" | head -200
    echo
    echo "== build.log tail"
    tail -40 "$run/build.log"
    return
  fi

  if grep -q ': error:' "$run/test.log"; then
    echo "== compile errors (test.log)"
    grep -n -B1 -A3 ': error:' "$run/test.log" | head -200
    echo
  fi

  if [ "$test_status" = timeout ]; then
    echo "== hang: processes and stacks are in $run/hang/"
    echo "-- last test lines started but not finished"
    # ◇ started の後に ✔ / ✘ が来ていないテストが止まっている候補
    grep -o '◇ Test .* started' "$run/test.log" | sed 's/◇ Test \(.*\) started/\1/' | grep -v '^run$' | while read -r t; do
      grep -qF -e "✔ Test $t " -e "✘ Test $t " "$run/test.log" || echo "  $t"
    done
    echo
  fi

  if grep -q '✘' "$run/test.log"; then
    echo "== failures"
    # recorded an issue の行と、その直後の ↳ の続き行をまとめて出す
    awk '/✘ Test .* recorded an issue/ {print; keep=1; next} keep && /^↳/ {print; next} {keep=0}' "$run/test.log"
    echo
    grep '✘ Test .* failed after\|✘ Suite \|✘ Test run with' "$run/test.log"
    echo
  fi

  if grep -q 'Fatal error\|Crashed\|\*\*\* Terminating\|Segmentation fault\|Illegal instruction\|Trace/BPT trap' "$run/test.log"; then
    echo "== crash"
    grep -n -A5 'Fatal error\|Crashed\|\*\*\* Terminating\|Segmentation fault\|Illegal instruction\|Trace/BPT trap' "$run/test.log" | head -80
    echo
  fi

  echo "== summary line"
  grep 'Test run with\|Executed .* tests\|Note: Some test targets' "$run/test.log" | grep -v 'Executed 0 tests' || echo "  (none — see test.log tail)"
  echo
  echo "== test.log tail"
  tail -30 "$run/test.log"
}
write_report > "$report"

echo
echo "== report: $report (latest: $root/latest/report.txt)"
head -1 "$report"
if [ "$build_status" -ne 0 ] || [ "$test_status" != 0 ]; then
  exit 1
fi
