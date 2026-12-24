allprojects {
    repositories {
        google()
        mavenCentral()
        // مطلوب لمكتبة Tesseract4Android (محرك OCR العربي/الإنجليزي المحلي دون اتصال).
        // راجع scripts/add_native_deps.sh ولا تضف هذا السطر مرة أخرى هناك.
        maven { url = uri("https://jitpack.io") }
    }
}

val newBuildDir: Directory = rootProject.layout.buildDirectory.dir("../../build").get()
rootProject.layout.buildDirectory.value(newBuildDir)

subprojects {
    val newSubprojectBuildDir: Directory = newBuildDir.dir(project.name)
    project.layout.buildDirectory.value(newSubprojectBuildDir)
}
subprojects {
    project.evaluationDependsOn(":app")
}

tasks.register<Delete>("clean") {
    delete(rootProject.layout.buildDirectory)
}
