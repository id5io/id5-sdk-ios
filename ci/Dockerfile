FROM swift:6.1

ARG SWIFTLINT_VERSION=0.63.2
ARG TARGETARCH

RUN apt-get update -qq && \
    apt-get install -qq -y --no-install-recommends curl unzip ca-certificates && \
    curl -sSL "https://github.com/realm/SwiftLint/releases/download/${SWIFTLINT_VERSION}/swiftlint_linux_${TARGETARCH}.zip" -o /tmp/swiftlint.zip && \
    unzip -q /tmp/swiftlint.zip -d /usr/local/bin && \
    chmod +x /usr/local/bin/swiftlint && \
    rm /tmp/swiftlint.zip && \
    apt-get clean && \
    rm -rf /var/lib/apt/lists/*

WORKDIR /work
