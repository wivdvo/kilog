import Foundation

extension PlanTools {
    static let instructions = """
        Reads and writes the training plan of kilog, the user's running app on the iPhone. The tools have the names, \
        dates, units and course format of the COROS MCP, so the same course can go to both.

        To plan a workout in both, send it to COROS first, because COROS has stricter rules and fewer dates, and then \
        send the same date and course to kilog. Each server has its own ids. To bring the two in line, query the same \
        dates in both, compare day by day, and ask the user which one is right where they differ. COROS can't move or \
        remove a workout; after doing that in kilog, tell the user to do it in the COROS app too.

        kilog keeps one session per day, with a total distance, an average pace and a note. It compares these with the \
        run, so they describe the whole workout, including warm-up and recovery. They are worked out from the sections \
        when every section has a distance, or a time with a pace range in seconds per km. Otherwise give an estimate as \
        totalDistance, so that the week's total is right. Give averagePace only for an even run.

        For gym work set sessionType to gym and write the exercises in courseDescription. COROS has no gym sessions in \
        its courses, only text on a ride or run. In kilog a gym session can also have empty sections.

        Changes reach the iPhone through iCloud, usually within a minute. Whether a session was run isn't known here.
        """

    // MARK: Parts

    private static let date = """
        {"type": "string", "description": "yyyyMMdd"}
        """

    private static let id = """
        {"type": "string", "description": "From kilog's queryTrainingSchedule, not from COROS."}
        """

    private static let section = """
        {"type": "object", "description": "A plain section, or an interval group with repeats and sets.", "properties": {
          "sectionType": {"type": "integer", "description": "1 warm-up, 2 training, 3 recovery, 4 cool-down."},
          "targetType": {"type": "integer", "description": "1 distance in meters, 2 time in seconds, 3 climb in meters, 4 open."},
          "targetValue": {"type": "integer"},
          "intensityType": {"type": "integer", "description": "1 heart rate, 2 pace, 3 effort pace, 4 power."},
          "sectionIntensity": {"type": "integer", "description": "Zone."},
          "intensityPercentStart": {"type": "integer"}, "intensityPercentEnd": {"type": "integer"},
          "intensityValueStart": {"type": "integer", "description": "Absolute range; for pace in seconds per km."},
          "intensityValueEnd": {"type": "integer"},
          "intervalGroup": {"type": "boolean"}, "repeats": {"type": "integer"},
          "sets": {"type": "array", "items": {"$ref": "#/$defs/Section"}}}}
        """

    private static let course = """
        {"type": "object", "description": "The same course as for the COROS MCP.", "properties": {
          "courseName": {"type": "string"},
          "courseDescription": {"type": "string", "description": "Shown in kilog below the name, as the session's note."},
          "sportType": {"type": "integer", "description": "1 running, 2 cycling (kept as a note only), 4 rest (plans only), 5 trail running."},
          "dayNo": {"type": "integer", "description": "Plans only: days after dayNo 0."},
          "sections": {"type": "array", "items": {"$ref": "#/$defs/Section"}}},
         "required": ["courseName", "courseDescription", "sportType", "sections"]}
        """

    private static let courses = """
        {"type": "array", "items": \(course)}
        """

    private static let details = """
        "totalDistance": {"type": "integer", "description": "Meters for the whole workout. Only for kilog; overrides what follows from the sections."},
        "averagePace": {"type": "integer", "description": "Seconds per km over the whole workout. Only for kilog, and only for an even run."},
        "sessionType": {"type": "string", "enum": ["gym"], "description": "Only for kilog: a gym session, alone or with a ride, but not on a day with a run."}
        """

    private static let dayDetails = """
        {"type": "array", "description": "What kilog needs beyond the courses, by day. Kept apart so that courseList can be the same for both.",
         "items": {"type": "object", "properties": {"dayNo": {"type": "integer"}, \(details)}, "required": ["dayNo"]}}
        """

    // MARK: Tools

    private static let json = """
        [
        {"name": "queryTrainingSchedule",
         "description": "kilog's planned sessions and races by day. Without dates: the current week, Monday to Sunday.",
         "annotations": {"readOnlyHint": true},
         "inputSchema": {"type": "object", "properties": {
           "startDate": {"type": "string", "description": "yyyyMMdd. Today if only endDate is given."},
           "endDate": {"type": "string", "description": "yyyyMMdd. The same as startDate if left out."}}}},
        {"name": "queryScheduledWorkoutDetails",
         "description": "One session with its course JSON, in the format of the COROS MCP. Use it before updateScheduledWorkout, and to copy a session to COROS.",
         "annotations": {"readOnlyHint": true},
         "inputSchema": {"type": "object", "properties": {"date": \(date), "idInPlan": \(id)}, "required": ["date", "idInPlan"]}},
        {"name": "createScheduledWorkout",
         "description": "Plan a workout on a day that has none yet, from today to a year ahead.",
         "annotations": {"readOnlyHint": false, "destructiveHint": false},
         "inputSchema": {"type": "object", "properties": {"date": \(date), "course": \(course), \(details)},
           "required": ["date", "course"], "$defs": {"Section": \(section)}}},
        {"name": "updateScheduledWorkout",
         "description": "Replace the session of a day completely. Start from the course JSON of queryScheduledWorkoutDetails, and send totalDistance and averagePace again if they were estimates.",
         "annotations": {"readOnlyHint": false, "destructiveHint": true},
         "inputSchema": {"type": "object", "properties": {"date": \(date), "idInPlan": \(id), "course": \(course), \(details)},
           "required": ["date", "idInPlan", "course"], "$defs": {"Section": \(section)}}},
        {"name": "moveScheduledWorkout",
         "description": "Move a session to a free day, also a missed one from the past. Only in kilog: the COROS MCP can't move workouts.",
         "annotations": {"readOnlyHint": false, "destructiveHint": false},
         "inputSchema": {"type": "object", "properties": {"date": \(date), "idInPlan": \(id),
           "newDate": {"type": "string", "description": "yyyyMMdd, from today to a year ahead."}},
           "required": ["date", "idInPlan", "newDate"]}},
        {"name": "removeScheduledWorkout",
         "description": "Remove the session of a day. Only in kilog: the COROS MCP can't remove workouts.",
         "annotations": {"readOnlyHint": false, "destructiveHint": true},
         "inputSchema": {"type": "object", "properties": {"date": \(date), "idInPlan": \(id)}, "required": ["date", "idInPlan"]}},
        {"name": "createTrainingPlan",
         "description": "Plan many days at once, with the same planInfo, courseList and phaseInfo as for COROS. kilog keeps only the days: the plan's name, overview, length and phases aren't saved. Several workouts on one dayNo become one session. Days that already have a session stop the whole call unless replaceExisting is true.",
         "annotations": {"readOnlyHint": false, "destructiveHint": true},
         "inputSchema": {"type": "object", "properties": {
           "planInfo": {"type": "object", "properties": {
             "planStartDate": {"type": "integer", "description": "yyyyMMdd, the day of dayNo 0."}}, "required": ["planStartDate"]},
           "courseList": \(courses), "dayDetails": \(dayDetails),
           "phaseInfo": {"type": "object", "description": "Accepted, not saved."},
           "replaceExisting": {"type": "boolean", "description": "Only after the user agreed to replace sessions."}},
           "required": ["planInfo", "courseList"], "$defs": {"Section": \(section)}}},
        {"name": "updateTrainingPlan",
         "description": "Replace only the days in courseList, each completely. A rest course (sportType 4, no sections) clears its day. Past days are skipped. Changing totalWeeks has no effect: send a rest course for each day that should go.",
         "annotations": {"readOnlyHint": false, "destructiveHint": true},
         "inputSchema": {"type": "object", "properties": {
           "planInfo": {"type": "object", "properties": {
             "planId": {"type": "string", "description": "yyyyMMdd, the day of dayNo 0. Not the Plan ID of COROS."}}, "required": ["planId"]},
           "courseList": \(courses), "dayDetails": \(dayDetails),
           "phaseInfo": {"type": "object", "description": "Accepted, not saved."}},
           "required": ["planInfo", "courseList"], "$defs": {"Section": \(section)}}}
        ]
        """

    /// The tools as MCP lists them. A test covers that the text is valid.
    static let definitions = try! JSONSerialization.jsonObject(with: Data(json.utf8)) as! [[String: Any]]
}
