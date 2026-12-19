# GovCon360 Liferay DXP image.
# Mirrors job-liferay/Dockerfile of jenkins-job-pipeline.
#
# BUILD CONTEXT = the Liferay Gradle workspace (the repo that contains
# modules/liferay-auth-bridge-api and modules/liferay-auth-bridge-impl),
# NOT this repository. Example:
#   docker build -f /path/to/govcon360-liferay-docker/Dockerfile -t app-liferay:latest /path/to/liferay-workspace
#
# The Gradle distribution is pre-cached at <workspace>/.gradle-dist/gradle-8.9-bin.zip
# (Jenkins copies it there before the build) so the build works without downloading Gradle.

FROM eclipse-temurin:21-jdk AS builder
WORKDIR /workspace

COPY . .

RUN mkdir -p /root/.gradle/wrapper/dists/gradle-8.9-bin/90cnw93cvbtalezasaz0blq0a \
    && cp /workspace/.gradle-dist/gradle-8.9-bin.zip /root/.gradle/wrapper/dists/gradle-8.9-bin/90cnw93cvbtalezasaz0blq0a/gradle-8.9-bin.zip \
    && chmod +x ./gradlew \
    && ./gradlew :modules:liferay-auth-bridge-api:jar :modules:liferay-auth-bridge-impl:jar --no-daemon

# Official Liferay DXP image: already contains Tomcat, the PostgreSQL JDBC driver and Java 21.
FROM liferay/dxp:2026.q1.0-lts
COPY --from=builder /workspace/modules/liferay-auth-bridge-api/build/libs/*.jar /opt/liferay/osgi/modules/
COPY --from=builder /workspace/modules/liferay-auth-bridge-impl/build/libs/*.jar /opt/liferay/osgi/modules/
