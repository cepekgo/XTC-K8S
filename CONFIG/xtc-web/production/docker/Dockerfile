# =========================
# Stage 1: Build
# =========================
FROM node:24-alpine AS build

WORKDIR /app

# copy dependency files
COPY package*.json ./

RUN npm install

# copy source
COPY . .

# copy env
COPY devops/.env-prod .env

# build production
RUN npm run build

# =========================
# Stage 2: Production
# =========================
FROM nginx:alpine

# hapus default config
RUN rm /etc/nginx/conf.d/default.conf

# copy custom nginx config
COPY devops/nginx.conf /etc/nginx/conf.d/default.conf

# copy hasil build
COPY --from=build /app/dist /usr/share/nginx/html

EXPOSE 80

CMD ["nginx", "-g", "daemon off;"]