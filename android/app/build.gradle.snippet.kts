// Merge into android/app/build.gradle.kts inside `android { defaultConfig { ... } }`
applicationId = "com.sadafm.mobile"
manifestPlaceholders += mapOf(
    "auth0Domain" to "dev-fffl5f080xabhazz.us.auth0.com",
    "auth0Scheme" to "com.sadafm.mobile",
)
