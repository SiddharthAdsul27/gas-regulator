package com.tinkering.gas.controller;

import com.tinkering.gas.service.MqttPublisherService;

import org.springframework.web.bind.annotation.*;
import java.util.HashMap;
import java.util.List;
import java.util.Map;

@RestController
@RequestMapping("/api/gas")
@CrossOrigin(origins = "*")
public class GasSensorController {

    private final MqttPublisherService mqttService;

    public GasSensorController(MqttPublisherService mqttService) {
        this.mqttService = mqttService;
    }
    @GetMapping("/sensor/history")
    public List<Map<String, Object>> getSensorHistory() {
        return mqttService.getSensorHistory();
    }
    @GetMapping("/sensor")
    public Map<String, Object> getGasSensorReading() {

        Map<String, Object> response = new HashMap<>();

        response.put("gasLevel", mqttService.getLatestGasLevel());
        response.put("lastUpdated", mqttService.getLastSensorUpdate());

        return response;
    }

    @GetMapping("/status")
    public Map<String, Object> getGasStatus() {

        Map<String, Object> response = new HashMap<>();

        response.put("gasLevel", mqttService.getLatestGasLevel());
        response.put("alarmActive", mqttService.isGasAlarmActive());
        response.put("lastUpdated", mqttService.getLastSensorUpdate());

        return response;
    }

}