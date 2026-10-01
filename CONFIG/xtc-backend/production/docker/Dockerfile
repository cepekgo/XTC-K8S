# =========================================================
# Base
# =========================================================
FROM node:24-bookworm-slim AS base


# =========================================================
# Dependencies
# =========================================================
FROM base AS deps

RUN apt-get update && apt-get install -y --no-install-recommends \
    python3 \
    make \
    g++ \
    pkg-config \
    libcairo2-dev \
    libpango1.0-dev \
    libgif-dev \
    libpixman-1-dev \
    libjpeg-dev \
    libfreetype6-dev \
    openssl \
    ca-certificates \
    && rm -rf /var/lib/apt/lists/*

WORKDIR /app

COPY package.json ./

COPY devops/production/secrets/xtc-prod-firebase-service-account.json ./

RUN npm install && \
    npm cache clean --force


# =========================================================
# Builder
# =========================================================
FROM base AS builder

RUN apt-get update && apt-get install -y --no-install-recommends \
    python3 \
    make \
    g++ \
    pkg-config \
    libcairo2-dev \
    libpango1.0-dev \
    libgif-dev \
    libpixman-1-dev \
    libjpeg-dev \
    libfreetype6-dev \
    openssl \
    ca-certificates \
    && rm -rf /var/lib/apt/lists/*

WORKDIR /app

COPY package.json ./

RUN npm install

COPY . .

# Dummy DATABASE_URL untuk prisma generate
ENV DATABASE_URL="mysql://dummy:dummy@localhost:3306/dummy"

RUN npx prisma generate

RUN npm run build


# =========================================================
# Production
# =========================================================
FROM base AS runner

WORKDIR /app

RUN apt-get update && apt-get install -y --no-install-recommends \
    netcat-openbsd \
    libcairo2 \
    libpango-1.0-0 \
    libgif7 \
    libpixman-1-0 \
    libjpeg62-turbo \
    libfreetype6 \
    openssl \
    curl \
    vim \
    ca-certificates \
    tzdata \
    && rm -rf /var/lib/apt/lists/*


# =========================================================
# grpcurl
# =========================================================
RUN GRPCURL_VERSION=1.9.3 && \
    curl -fsSL \
    https://github.com/fullstorydev/grpcurl/releases/download/v${GRPCURL_VERSION}/grpcurl_${GRPCURL_VERSION}_linux_x86_64.tar.gz \
    | tar -xz -C /usr/local/bin grpcurl && \
    chmod +x /usr/local/bin/grpcurl


# =========================================================
# Timezone
# =========================================================
ENV TZ=Asia/Jakarta


# =========================================================
# User
# =========================================================
RUN groupadd --system --gid 1001 nodejs && \
    useradd --system --uid 1001 \
    --gid nodejs \
    --create-home \
    nestjs


# =========================================================
# Logs
# =========================================================
RUN mkdir -p /app/logs && \
    chown -R nestjs:nodejs /app/logs


# =========================================================
# Dependencies
# =========================================================
COPY --from=deps \
    --chown=nestjs:nodejs \
    /app/node_modules \
    ./node_modules


# =========================================================
# Application
# =========================================================
COPY --from=builder \
    --chown=nestjs:nodejs \
    /app/dist \
    ./dist

COPY --from=builder \
    --chown=nestjs:nodejs \
    /app/prisma \
    ./prisma

COPY --from=builder \
    --chown=nestjs:nodejs \
    /app/scripts \
    ./scripts

COPY --from=builder \
    --chown=nestjs:nodejs \
    /app/src \
    ./src


# =========================================================
# Runtime config
# =========================================================
COPY --chown=nestjs:nodejs \
    package.json \
    ./

COPY --chown=nestjs:nodejs \
    tsconfig.json \
    ./

COPY --chown=nestjs:nodejs \
    prisma.config.ts \
    ./

COPY --chown=nestjs:nodejs \
    devops/production/secrets/xtc-prod-firebase-service-account.json \
    ./

COPY --chown=nestjs:nodejs \
    devops/production/secrets/doku-private-key.pem \
    ./

COPY --chown=nestjs:nodejs \
    devops/production/secrets/doku-public-key.pem \
    ./    

# =========================================================
# Prisma
# =========================================================
RUN npx prisma generate


# =========================================================
# Environment
# =========================================================
ENV NODE_ENV=production
ENV TZ=Asia/Jakarta


# =========================================================
# Security
# =========================================================
USER nestjs


# =========================================================
# Port
# =========================================================
EXPOSE 3000


# =========================================================
# Start
# =========================================================
CMD ["node", "dist/src/main"]