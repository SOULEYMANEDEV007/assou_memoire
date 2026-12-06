allprojects {
    repositories {
        google()
        mavenCentral()
    }
}

val newBuildDir: Directory =
    rootProject.layout.buildDirectory
        .dir("../../build")
        .get()
rootProject.layout.buildDirectory.value(newBuildDir)

subprojects {
    val newSubprojectBuildDir: Directory = newBuildDir.dir(project.name)
    project.layout.buildDirectory.value(newSubprojectBuildDir)

    if (project.name != "app") {
        project.afterEvaluate {
            if (project.plugins.hasPlugin("com.android.library")) {
                val android = project.extensions.findByName("android")
                if (android != null) {
                    val currentSdk = try {
                        android.javaClass.getMethod("getCompileSdk").invoke(android) as? Int
                    } catch (_: Exception) {
                        null
                    }
                    if (currentSdk == null || currentSdk < 36) {
                        try {
                            android.javaClass
                                .getMethod("setCompileSdk", Int::class.javaObjectType)
                                .invoke(android, 36)
                        } catch (_: Exception) {
                            android.javaClass
                                .getMethod("compileSdkVersion", Int::class.javaPrimitiveType)
                                .invoke(android, 36)
                        }
                    }
                }
            }
        }
    }
}
subprojects {
    project.evaluationDependsOn(":app")
}

tasks.register<Delete>("clean") {
    delete(rootProject.layout.buildDirectory)
}
