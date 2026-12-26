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
}
subprojects {
    project.evaluationDependsOn(":app")
}

subprojects {
    fun forceNdk(p: Project) {
        p.extensions.findByType(com.android.build.gradle.LibraryExtension::class.java)?.let {
            it.ndkVersion = "27.2.12479018"
        }
    }
    if (project.name != "app") {
        if (project.state.executed) {
            forceNdk(project)
        } else {
            project.afterEvaluate { forceNdk(this) }
        }
    }
}

tasks.register<Delete>("clean") {
    delete(rootProject.layout.buildDirectory)
}
