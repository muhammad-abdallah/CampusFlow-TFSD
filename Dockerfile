FROM eclipse-temurin:25-jdk-noble AS build
WORKDIR /workspace
COPY gradlew build.gradle settings.gradle ./
COPY gradle/ gradle/
RUN chmod +x gradlew
COPY src/ src/
# The test target runs the full suite against a separate Compose database.
FROM build AS tests
CMD ["./gradlew", "--no-daemon", "clean", "build"]
FROM build AS package
RUN ./gradlew --no-daemon bootJar && \
    mkdir -p /out && \
    set -- $(find build/libs -maxdepth 1 -type f -name '*.jar' ! -name '*-plain.jar') && \
    test "$#" -eq 1 && cp "$1" /out/app.jar
FROM eclipse-temurin:25-jre-noble AS runtime
RUN apt-get update && apt-get install -y --no-install-recommends curl && \
    rm -rf /var/lib/apt/lists/* && groupadd --system --gid 10001 campusflow && \
    useradd --system --uid 10001 --gid 10001 --home-dir /app --no-create-home campusflow
WORKDIR /app
COPY --from=package --chown=10001:10001 /out/app.jar /app/app.jar
USER 10001:10001
EXPOSE 8080
ENTRYPOINT ["java", "-jar", "/app/app.jar"]
