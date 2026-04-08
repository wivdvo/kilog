# Setup Instructions for HealthKit Integration

## Required Configuration Steps

### 1. Add HealthKit Capability
1. Open your project in Xcode
2. Select your app target
3. Go to the "Signing & Capabilities" tab
4. Click the "+ Capability" button
5. Add "HealthKit"

### 2. Add Privacy Description to Info.plist
You need to add a privacy description that explains why your app needs access to Health data.

Add this key to your Info.plist:
- **Key**: `NSHealthShareUsageDescription`
- **Value**: "kilog needs access to your running workouts to display your weekly mileage statistics."

You can also add this for updates (optional):
- **Key**: `NSHealthUpdateUsageDescription`
- **Value**: "kilog needs permission to update your health data."

### 3. Info.plist XML (if editing directly)
```xml
<key>NSHealthShareUsageDescription</key>
<string>kilog needs access to your running workouts to display your weekly mileage statistics.</string>
```

## Testing

### On Simulator
- HealthKit data can be simulated in the Health app on the simulator
- Add sample running workouts with distances

### On Device
- You'll need actual Health data or manually added workouts
- The app will request permission on first launch

## Features Implemented

✅ Fetches running workout data from Health
✅ Calculates weekly totals (Monday-Sunday)
✅ Displays 16 weeks of data
✅ Line chart with area fill
✅ Summary statistics (total, average, best week)
✅ Proper authorization handling
✅ Chronological display (oldest on left, newest on right)

## Chart Details
- X-axis: Week starting dates (Monday)
- Y-axis: Distance in kilometers
- Range: 16 weeks from now back
- Data points show every Monday's week
- Smooth interpolation between points
