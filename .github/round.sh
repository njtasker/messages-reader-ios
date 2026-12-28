# One round on a Mac that's kept: builds what changed, then runs the tests named. round.sh "test41Look test44Browse" ("" = only builds)
mkdir -p out/shots; T0=$(date +%s); took() { echo "TOOK $(($(date +%s) - T0)) s $1" | tee -a out/times.txt; T0=$(date +%s); }
node core/test-core.js > out/core.log 2>&1 || { tail -5 out/core.log | tee out/result.txt; exit 1; }
$RUNNER_TEMP/xcodegen/bin/xcodegen generate --use-cache > out/gen.log 2>&1
[ -d build/SourcePackages ] || for i in 1 2 3; do xcodebuild -resolvePackageDependencies -project Messages.xcodeproj -scheme Messages -derivedDataPath build > out/pkg.log 2>&1 && break; sleep 10; done
xcodebuild build-for-testing -project Messages.xcodeproj -scheme Messages -destination "generic/platform=iOS Simulator" ARCHS=arm64 COMPILER_INDEX_STORE_ENABLE=NO ENABLE_DEBUG_DYLIB=NO -derivedDataPath build -quiet IDEBuildingContinueBuildingAfterErrors=YES > out/build.log 2>&1 && ok=1 || ok=0
grep -E "error:|warning: .*(deprecat|never|unused|unreachable)|FAILED" out/build.log | sed "s#$PWD/##" | sort -u | head -80 > out/result.txt
took build; [ $ok = 1 ] || { cat out/result.txt; exit 1; }
[ -n "$1" ] || exit 0
xcrun simctl bootstatus "$DEVICE" -b > /dev/null 2>&1
if [ ! -f build/warm ]; then for i in $(seq 40); do [ "$(sysctl -n vm.loadavg | awk '{print int($2)}')" -lt 6 ] && break; sleep 5; done; touch build/warm; fi
took "iPhone ready"
pkill -f mock/server.js; (node mock/server.js 8799 > out/mock.log 2>&1 &); rm -f ~/Library/Logs/DiagnosticReports/Messages*
only=""; for t in $1; do only="$only -only-testing:MessagesUITests/AppTests/$t"; done
TEST_RUNNER_SHOTS="$PWD/out/shots" xcodebuild test-without-building -xctestrun build/Build/Products/*.xctestrun -destination "id=$DEVICE" $only 2>&1 | tee out/test.log | grep --line-buffered -E "Test Case|TOOK|STATE|error:|core.js|Fatal|\*\*" | tee -a out/result.txt
took tests; mkdir -p out/crash; cp ~/Library/Logs/DiagnosticReports/Messages* out/crash/ 2>/dev/null || true
