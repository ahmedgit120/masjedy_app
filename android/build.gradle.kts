allprojects {
    repositories {
        google()
        mavenCentral()
    }
}

val newBuildDir = rootProject.layout.buildDirectory.dir("../../build").get()
rootProject.layout.buildDirectory.set(newBuildDir)

subprojects {
    val newSubprojectBuildDir: Directory = newBuildDir.dir(project.name)
    project.layout.buildDirectory.value(newSubprojectBuildDir)
    
    afterEvaluate {
        if (project.hasProperty("android")) {
            (project.extensions.getByName("android") as com.android.build.gradle.BaseExtension).apply {
                // 36 (was 35 in repo): locked sqflite_android 2.4.2+3 references
                // Build.VERSION_CODES.BAKLAVA (API 36) and does not compile against 35.
                compileSdkVersion(36)
                buildToolsVersion = "35.0.0"
                ndkVersion = "29.0.14033849"
            }
        }
    }
}



tasks.register<Delete>("clean") {
    delete(rootProject.layout.buildDirectory)
}