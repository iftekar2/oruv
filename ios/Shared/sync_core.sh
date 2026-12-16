#!/bin/sh
# Copies the shared shield core into the app and every Screen Time extension.
# Run after editing ios/Shared/OruvShieldCore.swift.
set -e
cd "$(dirname "$0")/.."
for dir in Runner DeviceActivityMonitorExtension ShieldActionExtension ShieldConfigurationExtension; do
  cp Shared/OruvShieldCore.swift "$dir/OruvShieldCore.swift"
done
echo "Synced OruvShieldCore.swift into 4 targets"
