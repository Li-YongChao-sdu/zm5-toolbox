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
    // Allow a short writable staging path when the shared package cache is read-only.
    System.getenv("ZM5_CXX_STAGING")?.let { staging ->
        project.plugins.withId("com.android.library") {
            project.extensions.configure<com.android.build.api.dsl.LibraryExtension> {
                externalNativeBuild.cmake.buildStagingDirectory =
                    file("$staging/${project.name}")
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
