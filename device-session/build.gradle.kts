plugins {
    kotlin("multiplatform")
}

kotlin {
    jvmToolchain(17)
    jvm()
    iosArm64()
    iosSimulatorArm64()

    compilerOptions {
        freeCompilerArgs.add("-Xexpect-actual-classes")
    }

    sourceSets {
        commonMain {
            kotlin.srcDir("src/main/kotlin")
            dependencies {
                api(project(":protocol-core"))
            }
        }
        jvmTest {
            kotlin.srcDir("src/test/kotlin")
            resources.srcDir("src/test/resources")
            dependencies {
                implementation("junit:junit:4.13.2")
            }
        }
    }
}

tasks.register<JavaExec>("verify") {
    dependsOn("jvmTestClasses")
    classpath = configurations.getByName("jvmTestRuntimeClasspath") +
        kotlin.jvm().compilations["test"].output.allOutputs
    mainClass.set("io.openhoyi.session.SessionChecksKt")
}
tasks.named("jvmTest") { dependsOn("verify") }
tasks.check { dependsOn("verify") }
