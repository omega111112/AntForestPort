#!/bin/sh
set -eu
root="$(dirname "$0")/.."
source_file="$root/antforest/AntForestManager.m"
header_file="$root/antforest/AntForestManager.h"
entry_file="$root/PortEntry.m"

echo "[1/3] Checking logs are written to a rolling file instead of NSUserDefaults..."
grep -Fq 'stringByAppendingPathComponent:[NSString stringWithFormat:@"AntForestPort_%@.log", afSafeLogScope6545()]' "$source_file"
grep -Fq 'sAFLogDirty = YES;' "$source_file"
grep -Fq '[self scheduleLogFlushIfNeeded];' "$source_file"
grep -Fq 'stringByAppendingString:@".1"' "$source_file"

echo "[2/3] Checking logs are loaded back from the file at launch..."
grep -Fq 'manager.logRecord = afLoadLogRecords(unarchiveDataSafe(logs, NSArray.class));' "$entry_file"
grep -Fq 'componentsSeparatedByString:@"\n\x1e"' "$entry_file"

echo "[3/3] Checking periodic maintenance exists and is reachable..."
grep -Fq -- '-(void)performMaintenance:(BOOL)force;' "$header_file"
grep -Fq -- '- (void)performMaintenance:(BOOL)force {' "$source_file"
grep -Fq '[[AntForestManager sharedInstance] performMaintenance:NO];' "$entry_file"

echo "All file log checks passed successfully!"
