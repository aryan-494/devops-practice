FROM node:22-alpine

WORKDIR /app

# Copy dependency manifests first
COPY --chown=node:node package.json package-lock.json ./

# Install production dependencies
RUN npm ci --omit=dev \
    && npm cache clean --force

# Copy application source
COPY --chown=node:node . .

# Run as non-root
USER node

# Document application port
EXPOSE 3000

# Health check
HEALTHCHECK \
  --interval=30s \
  --timeout=5s \
  --start-period=10s \
  --retries=3 \
  CMD wget -q -O /dev/null http://127.0.0.1:3000/health || exit 1

# Start application
CMD ["node", "server.js"]