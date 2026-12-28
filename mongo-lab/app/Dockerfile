FROM python:3.12-slim
WORKDIR /app
COPY requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt
# app.py plus the helper scripts (exp4_migrate.py, exp4_tools.py)
COPY *.py .
RUN useradd -m appuser
USER appuser
CMD ["python", "app.py"]
