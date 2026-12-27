#!/bin/sh
set -eu
source_file="$(dirname "$0")/../antforest/AntForestManager.m"

echo "[1/2] Checking the scan watchdog judges by progress instead of a fixed timeout..."
grep -Fq 'static const NSTimeInterval kScanStallSeconds = 75.0;' "$source_file"
grep -Fq 'static const NSTimeInterval kScanHardCapSeconds = 240.0;' "$source_file"
grep -Fq 'self.lastScanStartTime = [[NSDate date] timeIntervalSince1970]; // 每一轮都刷新计时' "$source_file"
grep -Fq 'sScanHardStartAt = now;' "$source_file"
grep -Fq 'now - self.lastScanStartTime > kScanStallSeconds' "$source_file"

echo "[2/2] Checking stations that reopen too often are cooled down..."
grep -Fq 'static BOOL afStationShouldSkipActions(NSString *stationKey) {' "$source_file"
grep -Fq 'afStationShouldSkipActions(afStationKeyForUrl(lowerUrl))' "$source_file"
grep -Fq 'if (stationCooling) return;' "$source_file"
grep -Fq 'sStationCooldownUntil[stationKey] = @(now + 1200.0);' "$source_file"

echo "All station gate checks passed successfully!"
