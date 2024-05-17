import cv2
import numpy as np

# Load pre-trained object detection model (you need to have these files in your project)
net = cv2.dnn.readNetFromCaffe('deploy.prototxt', 'res10_300x300_ssd_iter_140000.caffemodel')

def detect_objects(image):
    # Convert the image to a blob
    blob = cv2.dnn.blobFromImage(image, 1.0, (300, 300), (104.0, 177.0, 123.0))
    
    # Set the input to the model
    net.setInput(blob)
    
    # Perform forward pass to get detections
    detections = net.forward()
    
    # List to hold detection results
    results = []
    
    # Loop over detections
    for i in range(detections.shape[2]):
        confidence = detections[0, 0, i, 2]
        if confidence > 0.5:
            box = detections[0, 0, i, 3:7] * np.array([image.shape[1], image.shape[0], image.shape[1], image.shape[0]])
            (startX, startY, endX, endY) = box.astype("int")
            results.append((startX, startY, endX, endY, confidence))
    
    return results
