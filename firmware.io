#include <ESP8266WiFi.h>
#include <WiFiClientSecure.h>
#include <PubSubClient.h>
#include <Servo.h>
#include <math.h>

// ==================================================
// 1. WIFI CONFIGURATION
// ==================================================

const char* ssid = "YOUR_WIFI_SSID";
const char* password = "YOUR_WIFI_PASSWORD";


// ==================================================
// 2. EMQX MQTT CONFIGURATION
// ==================================================

const char* mqtt_server = "YOUR_EMQX_BROKER_URL";
const int mqtt_port = 8883;
const char* mqtt_user = "YOUR_MQTT_USER";
const char* mqtt_password = "YOUR_MQTT_PASSWORD";

// Existing MQTT topics - DO NOT CHANGE
const char* sensorTopic = "home/kitchen/gas/sensor";
const char* commandTopic = "home/kitchen/gas/command";
const char* alertTopic = "home/kitchen/gas/alert";

// ==================================================
// 3. HARDWARE & MQ-6 CALIBRATION CONFIGURATION
// ==================================================

const int GAS_PIN = A0;
const int SERVO_PIN = D1;

// MQ-6 Sensor Calibration Constants
const float VC = 4.3;           // Measured supply voltage (V)
const float RL = 802.0;         // Measured load resistance (Ohms)
const float R0 = 851.85;        // Clean-air baseline R0 (Ohms)

// Safety threshold in PPM (1000 ppm is standard domestic LPG shutoff target)
const float GAS_THRESHOLD_PPM = 1000.0;

// 360° Continuous Servo Settings
const int SERVO_STOP = 90;
const int SERVO_OPEN_SPEED = 0;     // Spin direction to open (swap 0 and 180 if reversed)
const int SERVO_CLOSE_SPEED = 180;  // Spin direction to close

// Time (in ms) needed for the servo to rotate ~90 degrees.
const int TURN_TIME_MS = 450;

// ==================================================
// 4. MQTT AND HARDWARE OBJECTS
// ==================================================

WiFiClientSecure espClient;
PubSubClient client(espClient);

Servo gasServo;

// ==================================================
// 5. GLOBAL VARIABLES
// ==================================================

unsigned long lastSensorRead = 0;
const unsigned long SENSOR_INTERVAL = 1000;

float gasPPM = 0.0;

bool gasAlertSent = false;
bool isValveOpen = false;  // Tracks valve state (assumes valve starts CLOSED)

// ==================================================
// 6. MQ-6 PPM CALCULATION
// ==================================================

float readGasPPM() {
  // Average 10 samples to reduce ADC noise
  long adcSum = 0;
  for (int i = 0; i < 10; i++) {
    adcSum += analogRead(GAS_PIN);
    delay(2);
  }
  float rawADC = adcSum / 10.0;

  // Convert NodeMCU ADC (0-1023 over 3.3V) to VRL
  float vrl = (rawADC / 1023.0) * 3.3;

  // Prevent division by zero or invalid readings
  if (vrl <= 0.01) return 0.0;
  if (vrl >= VC) return 10000.0;

  // Calculate sensor resistance Rs
  float rs = ((VC / vrl) - 1.0) * RL;

  // Calculate Rs/R0 ratio and convert to LPG ppm
  float ratio = rs / R0;
  float ppm = 1000.0 * pow(ratio, -2.38);

  // Clamp to MQ-6 datasheet valid range (0 to 10,000 ppm)
  if (ppm > 10000.0) return 10000.0;
  if (ppm < 0.0) return 0.0;

  return ppm;
}

// ==================================================
// 7. SERVO VALVE CONTROL (360° TIMED)
// ==================================================

void closeValve() {
  if (!isValveOpen) {
    Serial.println("Valve is already closed.");
    return;
  }

  Serial.println("Closing valve...");
  gasServo.attach(SERVO_PIN);
  gasServo.write(SERVO_CLOSE_SPEED);
  delay(TURN_TIME_MS);
  gasServo.write(SERVO_STOP);
  delay(50);
  gasServo.detach();  // Detach to prevent slow creeping/jitter

  isValveOpen = false;
  Serial.println("Valve closed.");
}

void openValve() {
  if (isValveOpen) {
    Serial.println("Valve is already open.");
    return;
  }

  Serial.println("Opening valve...");
  gasServo.attach(SERVO_PIN);
  gasServo.write(SERVO_OPEN_SPEED);
  delay(TURN_TIME_MS);
  gasServo.write(SERVO_STOP);
  delay(50);
  gasServo.detach();  // Detach to prevent slow creeping/jitter

  isValveOpen = true;
  Serial.println("Valve opened.");
}

// ==================================================
// 8. WIFI CONNECTION
// ==================================================

void setup_wifi() {
  Serial.println();
  Serial.print("Connecting to WiFi: ");
  Serial.println(ssid);

  WiFi.mode(WIFI_STA);
  WiFi.begin(ssid, password);

  while (WiFi.status() != WL_CONNECTED) {
    delay(500);
    Serial.print(".");
  }

  Serial.println();
  Serial.println("WiFi connected!");
  Serial.print("IP Address: ");
  Serial.println(WiFi.localIP());
}

// ==================================================
// 9. MQTT MESSAGE CALLBACK
// ==================================================

void callback(char* topic, byte* payload, unsigned int length) {
  String message = "";

  for (unsigned int i = 0; i < length; i++) {
    message += (char)payload[i];
  }

  message.trim();  // Remove any accidental spaces or newline characters

  Serial.println();
  Serial.println("MQTT MESSAGE RECEIVED");
  Serial.print("Topic: ");
  Serial.println(topic);
  Serial.print("Payload: ");
  Serial.println(message);

  if (String(topic) == commandTopic) {
    if (message == "OFF") {
      Serial.println("COMMAND: CLOSE VALVE");
      closeValve();
    }
    else if (message == "ON") {
      Serial.println("COMMAND: OPEN VALVE");

      // Check the gas level in PPM before opening
      float currentPPM = readGasPPM();

      Serial.print("Current gas level (PPM): ");
      Serial.println(currentPPM, 1);

      if (currentPPM > GAS_THRESHOLD_PPM) {
        Serial.println("DANGER: High gas detected!");
        Serial.println("Valve opening blocked.");
        closeValve();
      }
      else {
        Serial.println("Gas level acceptable.");
        openValve();
      }
    }
    else {
      Serial.println("Unknown valve command.");
    }
  }
}

// ==================================================
// 10. MQTT RECONNECTION
// ==================================================

void reconnect() {
  while (!client.connected()) {
    Serial.println("Connecting to EMQX...");

    String clientId = "GasGuard_NodeMCU_" + String(ESP.getChipId(), HEX) + "_" + String(random(1000));

    if (client.connect(clientId.c_str(), mqtt_user, mqtt_password)) {
      Serial.println("MQTT connected successfully!");

      if (client.subscribe(commandTopic)) {
        Serial.println("Subscribed to command topic!");
      } else {
        Serial.println("Subscription failed!");
      }
    }
    else {
      Serial.print("MQTT connection failed. State: ");
      Serial.println(client.state());
      delay(3000);
    }
  }
}

// ==================================================
// 11. PUBLISH GAS SENSOR READING
// ==================================================

void publishGasReading() {
  gasPPM = readGasPPM();

  Serial.print("Gas concentration: ");
  Serial.print(gasPPM, 1);
  Serial.println(" ppm");

  char payload[16];
  snprintf(payload, sizeof(payload), "%d", (int)round(gasPPM));

  // Retained sensor reading - same as existing firmware
  if (client.publish(sensorTopic, payload, true)) {
    Serial.println("Sensor reading published!");
  } else {
    Serial.println("Sensor publishing failed!");
  }
}

// ==================================================
// 12. GAS LEAK DETECTION
// ==================================================

void checkGasLevel() {
  if (gasPPM > GAS_THRESHOLD_PPM) {
    Serial.println("DANGER: HIGH GAS LEVEL DETECTED!");

    // Immediately close servo (will only spin if currently open)
    closeValve();

    // Publish alert only once per detection episode
    if (!gasAlertSent) {
      if (client.publish(alertTopic, "LEAK_DETECTED")) {
        Serial.println("Gas leak alert published!");
      }
      gasAlertSent = true;
    }
  }
  else {
    // Allow a new alert if another detection occurs later
    gasAlertSent = false;
  }
}

// ==================================================
// 13. SETUP
// ==================================================

void setup() {
  Serial.begin(115200);

  Serial.println();
  Serial.println("================================");
  Serial.println("   GASGUARD NODEMCU ESP8266");
  Serial.println("================================");

  // Keep servo stopped and detached on startup (manually place horn in CLOSED position)
  gasServo.attach(SERVO_PIN);
  gasServo.write(SERVO_STOP);
  delay(50);
  gasServo.detach();
  isValveOpen = false;

  setup_wifi();

  // Initial testing only:
  // Disables TLS certificate verification.
  espClient.setInsecure();

  client.setServer(mqtt_server, mqtt_port);
  client.setCallback(callback);

  client.setKeepAlive(60);
  client.setBufferSize(256);
}

// ==================================================
// 14. MAIN LOOP
// ==================================================

void loop() {
  // Maintain WiFi connection
  if (WiFi.status() != WL_CONNECTED) {
    Serial.println("WiFi disconnected!");
    setup_wifi();
  }

  // Maintain MQTT connection
  if (!client.connected()) {
    reconnect();
  }

  // Process incoming MQTT messages
  client.loop();

  unsigned long currentTime = millis();

  // Read and publish sensor data every 2 seconds
  if (currentTime - lastSensorRead >= SENSOR_INTERVAL) {
    lastSensorRead = currentTime;

    publishGasReading();
    checkGasLevel();
  }
}
