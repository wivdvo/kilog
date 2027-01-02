# kilog MCP

An MCP server for the Plan tab, so that an agent such as Claude can read and write planned
sessions. It runs on the Mac and uses the same iCloud store as the iPhone app, so there is
nothing to host and no login of its own.

The tools have the names, dates (`yyyyMMdd`), units (meters, seconds, seconds per km) and
course format of the COROS MCP. An agent connected to both can send the same course to each.

| Tool | Same as in COROS |
| --- | --- |
| `queryTrainingSchedule` | yes, with kilog's races |
| `queryScheduledWorkoutDetails` | yes |
| `createScheduledWorkout`, `updateScheduledWorkout` | yes, plus optional `totalDistance`, `averagePace` and `sessionType` |
| `createTrainingPlan`, `updateTrainingPlan` | same `courseList`, plus optional `dayDetails` with the same three by day; the plan's name, length and phases aren't kept |
| `moveScheduledWorkout`, `removeScheduledWorkout` | only in kilog |

## Install

Needs Xcode signed in to the developer account, and the Mac on the same Apple Account as the iPhone.

    ./install.sh

Claude desktop app: add this to `~/Library/Application Support/Claude/claude_desktop_config.json`
and restart the app.

    { "mcpServers": { "kilog": { "command": "/Users/NAME/Applications/kilogMCP.app/Contents/MacOS/kilogMCP" } } }

Claude Code:

    claude mcp add --scope user kilog ~/Applications/kilogMCP.app/Contents/MacOS/kilogMCP

The signing profile expires after a year at most. If the server stops starting, run `install.sh` again.

## What to know

- kilog has one session per day: a distance, a pace and a note. Several workouts on a day are combined.
- `sessionType` is `gym` or left out. A gym session has no distance, so a day with a run can't be one. Its
  exercises are text, and its sections may be empty.
- The sections of a course are kept next to the session until it is edited or moved in the app, which
  saves only what it shows. After that, the course is made from the distance, pace and note.
- iCloud keeps the last write of the whole plan. An edit on the iPhone that hasn't reached the Mac yet can
  be lost if the server saves at that moment.
- Whether a session was run isn't in iCloud, so the server doesn't know it.

## Test

    swift test

The code is in `Sources/Core`. Only `Sources/App/main.swift` needs iCloud, and the tests don't cover it.
