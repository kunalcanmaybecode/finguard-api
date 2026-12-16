FROM public.ecr.aws/docker/library/python:3.12-slim

# Create a non-root user for production security
RUN useradd --create-home --shell /bin/bash appuser

WORKDIR /app

# Copy uv for fast parallel wheel downloads
COPY --from=ghcr.io/astral-sh/uv:latest /uv /bin/uv

# 1. Install CPU-only PyTorch first to avoid ~2GB of unused CUDA libraries
RUN uv pip install --system --no-cache-dir torch --index-url https://download.pytorch.org/whl/cpu

# 2. Install pinned Python dependencies (throttled concurrency for stable downloads)
COPY requirements.txt .
ENV UV_CONCURRENT_DOWNLOADS=4
ENV UV_HTTP_TIMEOUT=300
RUN uv pip install --system --no-cache-dir -r requirements.txt

# 3. Pre-download embedding model weights into /app/.cache so cold starts are fast
ENV HF_HOME=/app/.cache/huggingface
RUN python -c "from sentence_transformers import SentenceTransformer; SentenceTransformer('sentence-transformers/all-MiniLM-L6-v2')"

# 4. Copy application code and knowledge base, then transfer ownership to non-root user
COPY main.py security.py rag_engine.py policies.json .
RUN chown -R appuser:appuser /app

USER appuser

EXPOSE 8000

HEALTHCHECK --interval=30s --timeout=5s --start-period=25s --retries=3 \
  CMD python -c "import urllib.request; urllib.request.urlopen('http://localhost:8000/health')" || exit 1

CMD ["uvicorn", "main:app", "--host", "0.0.0.0", "--port", "8000"]