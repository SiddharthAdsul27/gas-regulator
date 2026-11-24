package com.tinkering.gas.service;

import jakarta.annotation.PostConstruct;
import jakarta.annotation.PreDestroy;

import org.springframework.stereotype.Service;
import org.springframework.beans.factory.annotation.Value;

import org.eclipse.paho.client.mqttv3.*;

import java.time.Instant;
import java.util.ArrayList;
import java.util.List;
import java.util.Map;
import java.util.HashMap;
import java.util.concurrent.ConcurrentLinkedDeque;

@Service
public class MqttPublisherService {

    @Value("${mqtt.broker.url}")
    private String brokerUrl;

    @Value("${mqtt.username}")
    private String username;

    @Value("${mqtt.password}")
    private String password;

    private MqttClient client;

    // Latest sensor reading received from ESP32
    private volatile Integer latestGasLevel = null;
    private volatile Instant lastSensorUpdate = null;

    private static final String COMMAND_TOPIC =
            "home/kitchen/gas/command";

    private static final String SENSOR_TOPIC =
            "home/kitchen/gas/sensor";

    private static final String ALERT_TOPIC =
            "home/kitchen/gas/alert";

    private volatile boolean gasAlarmActive = false;

    // Establish a persistent MQTT connection when Spring Boot starts
    @PostConstruct
    public void connectToMqtt() throws MqttException {

        client = new MqttClient(
                brokerUrl,
                MqttClient.generateClientId()
        );

        MqttConnectOptions options = new MqttConnectOptions();
        options.setUserName(username);
        options.setPassword(password.toCharArray());
        options.setAutomaticReconnect(true);
        options.setCleanSession(true);

        client.setCallback(new MqttCallbackExtended() {

            @Override
            public void connectComplete(
                    boolean reconnect,
                    String serverURI
            ) {
                System.out.println("MQTT connected: " + serverURI);

                try {
                    // Subscribe to live gas sensor readings
                    client.subscribe(SENSOR_TOPIC, 0);

                    System.out.println(
                            "Subscribed to: " + SENSOR_TOPIC
                    );

                    // Subscribe to gas leak alerts
                    client.subscribe(ALERT_TOPIC, 1);

                    System.out.println(
                            "Subscribed to: " + ALERT_TOPIC
                    );

                    // Subscribe to gas valve commands (optional for backend monitoring)
                    // ESP32 must remain subscribed independently.

                } catch (MqttException e) {
                    e.printStackTrace();
                }
            }


            @Override
            public void messageArrived(
                    String topic,
                    MqttMessage message
            ) {
                String payload =
                        new String(message.getPayload()).trim();

                if (SENSOR_TOPIC.equals(topic)) {
                    try {
                        int gasLevel = Integer.parseInt(payload);

                        latestGasLevel = gasLevel;
                        lastSensorUpdate = Instant.now();

                        Map<String, Object> reading = new HashMap<>();
                        reading.put("gasLevel", gasLevel);
                        reading.put("timestamp", lastSensorUpdate.toString());

                        sensorHistory.addLast(reading);

                        while (sensorHistory.size() > MAX_HISTORY) {
                            sensorHistory.pollFirst();
                        }

                        System.out.println("Live gas level: " + gasLevel);

                    } catch (NumberFormatException e) {
                        System.out.println("Invalid sensor reading");
                    }
                }

                if (ALERT_TOPIC.equals(topic)) {

                    if ("LEAK_DETECTED".equals(payload)) {
                        gasAlarmActive = true;
                        System.out.println("!!! GAS LEAK ALERT RECEIVED !!!");
                    }

                    else if ("ALARM_RESET".equals(payload)) {
                        gasAlarmActive = false;
                        System.out.println("Gas alarm reset received.");
                    }
                }
            }

            @Override
            public void connectionLost(Throwable cause) {
                System.out.println("MQTT connection lost!");
                if (cause != null) {
                    cause.printStackTrace();
                }
            }

            @Override
            public void deliveryComplete(IMqttDeliveryToken token) {
                // Not required for sensor reception
            }
        });

        client.connect(options);

        System.out.println("GasGuard MQTT service started!");
    }
    private final ConcurrentLinkedDeque<Map<String, Object>> sensorHistory =
            new ConcurrentLinkedDeque<>();

    private static final int MAX_HISTORY = 60;
    // Publish OFF command
    public void publishOffCommand() throws MqttException {
        publishCommand("OFF");
    }
    public void publishResetAlarmCommand() throws MqttException {
        if (client == null || !client.isConnected()) {
            throw new MqttException(
                    MqttException.REASON_CODE_CLIENT_NOT_CONNECTED
            );
        }

        MqttMessage message =
                new MqttMessage("ALARM_RESET".getBytes());

        message.setQos(1);

        client.publish("home/kitchen/gas/alert", message);
    }
    // Publish ON command
    public void publishOnCommand() throws MqttException {
        publishCommand("ON");
    }

    private void publishCommand(String command) throws MqttException {

        if (client == null || !client.isConnected()) {
            throw new MqttException(MqttException.REASON_CODE_CLIENT_NOT_CONNECTED);
        }

        MqttMessage message = new MqttMessage(command.getBytes());
        message.setQos(1);

        client.publish(COMMAND_TOPIC, message);

        System.out.println("Published command: " + command);
    }

    // Return the latest sensor reading
    public Integer getLatestGasLevel() {
        return latestGasLevel;
    }

    // Return when the last reading arrived
    public Instant getLastSensorUpdate() {
        return lastSensorUpdate;
    }
    public boolean isGasAlarmActive() {
        return gasAlarmActive;
    }
    public List<Map<String, Object>> getSensorHistory() {
        return new ArrayList<>(sensorHistory);
    }

    // Disconnect cleanly when Spring Boot shuts down
    @PreDestroy
    public void disconnect() {
        try {
            if (client != null && client.isConnected()) {
                client.disconnect();
                client.close();
            }
        } catch (MqttException e) {
            e.printStackTrace();
        }
    }
}