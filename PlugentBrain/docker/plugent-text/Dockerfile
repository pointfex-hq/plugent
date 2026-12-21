FROM python:3.12-slim
WORKDIR /srv
RUN pip install --no-cache-dir --only-binary=:all: numpy==2.5.5 onnxruntime==1.32.0 tokenizers==0.23.3
COPY encoder.py .
USER 65534:65534
CMD ["python", "encoder.py"]
