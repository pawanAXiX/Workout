package enum WorkoutGuideCatalog {
    // Public YouTube links checked against video metadata. Keep the built-in
    // exercise names exact so the catalog never assigns a different variation.
    private static let videos = Dictionary(uniqueKeysWithValues: ([
        "Barbell Curl": "FAEWpmb9YQs",
        "Barbell Squat": "3PRwtVpyslo",
        "Bulgarian Split Squat": "SkNsa3eBwLA",
        "Cable Chest Fly": "T7unVbaT7bM",
        "Cable Crunch": "dkGwcfo9zto",
        "Cable Lateral Raises": "epjuphvl0is",
        "Cable Low-to-High Fly": "KFl3Re5UbPo",
        "Close-Grip Bench Press": "LJeqLAmJLfs",
        "Dumbbell Lateral Raises": "PzsMitRdI_8",
        "Dumbbell Shrugs": "LgHXdl9tRmY",
        "Face Pulls": "DvjmJdEswQ4",
        "Flat Barbell Bench Press": "CayG6UYqL8g",
        "Hammer Curl": "CFBZ4jN1CMI",
        "Hanging Knee Raise": "l7OroezzX9k",
        "Hip Thrust": "6W-ViLupxKE",
        "Incline Dumbbell Curl": "DCe8f6vMe9A",
        "Incline Dumbbell Press": "IP4oeKh1Sd4",
        "Lat Pulldown": "rpkWBC1gCcE",
        "Leg Extension": "4ZDm5EbiFI8",
        "Leg Press": "cDGOn-yfKJA",
        "Lying Leg Curl": "lUH80pneL5w",
        "Neutral-Grip Lat Pulldown": "ywhh5jbw1PI",
        "Overhead Cable Triceps Extension": "57fWTQID-1Y",
        "Preacher Curl Machine": "R-8Sa0_qiws",
        "Reverse Pec Deck": "vpPjY_2Kq1A",
        "Romanian Deadlift": "xgusDooVfKU",
        "Rope Triceps Pushdown": "JVUHV3XWCWw",
        "Seated Cable Row": "CsROhQ1onAg",
        "Seated Calf Raises": "ORY-ke6vcgk",
        "Seated Dumbbell Shoulder Press": "E9ShwbwZ1zw",
        "Seated Leg Curl": "EqCsK_vlnfE",
        "Single-arm Landmine Press": "Sjb5meztfSE",
        "Standing Calf Raises": "n-5T_oYc1oU",
        "Straight-Arm Cable Pulldown": "CLlpzP02cgs",
        "T-Bar Row": "Tm-IDnE_gzY",
    ] as [String: String]).map { (Exercise.key($0.key), $0.value) })

    package static func video(for exercise: String) -> WorkoutVideo? {
        videos[Exercise.key(exercise)].map { WorkoutVideo(videoID: $0) }
    }
}
