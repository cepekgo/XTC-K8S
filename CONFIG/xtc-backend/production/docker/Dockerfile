# Gunakan image Node.js sebagai basis
FROM node:24

# Set working directory
WORKDIR /app

# Timezone WIB
ENV TZ=Asia/Jakarta

# install curl & tar
RUN apt-get update && apt-get install -y \
    netcat-openbsd \
    curl \
    tzdata\
    && ln -snf /usr/share/zoneinfo/${TZ} /etc/localtime \
    && echo ${TZ} > /etc/timezone \
    && curl -fL https://github.com/fullstorydev/grpcurl/releases/download/v1.9.3/grpcurl_1.9.3_linux_amd64.deb \
    -o /tmp/grpcurl.deb \
    && apt install -y /tmp/grpcurl.deb \
    && rm -f /tmp/grpcurl.deb \
    && rm -rf /var/lib/apt/lists/*

# Copy file package.json dan package-lock.json
COPY package*.json ./

# Install dependencies
RUN npm install
# RUN npm install class-transformer

# Copy seluruh file proyek ke dalam container
COPY . .

#COPY .env.production .env

# Generate Prisma client
RUN npx prisma generate

# Build aplikasi
RUN npm run build

# Ekspos port aplikasi
EXPOSE 3000

# Jalankan aplikasi
CMD ["npm", "run", "start:prod"]