FROM python:3.13-slim
WORKDIR /app
COPY collector.py devices.py ./
USER 1000:1000
CMD ["python3", "-u", "collector.py"]
