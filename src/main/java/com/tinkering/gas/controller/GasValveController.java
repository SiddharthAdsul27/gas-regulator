package com.tinkering.gas.controller;
import org.springframework.web.bind.annotation.*;
import org.springframework.http.ResponseEntity;
import org.springframework.beans.factory.annotation.Autowired;

import com.tinkering.gas.entity.GasLog;
import com.tinkering.gas.service.MqttPublisherService;
import com.tinkering.gas.repository.GasLogRepository;

import java.time.LocalDateTime;
@RestController
@RequestMapping("/api/gas")
public class GasValveController {
    @Autowired private MqttPublisherService mqttService;
    @Autowired private GasLogRepository logRepository; // standard JpaRepository

    @PostMapping("/off")
    public ResponseEntity<String> turnGasOff() {
        try {
            mqttService.publishOffCommand();

            GasLog log = new GasLog();
            log.setTimestamp(LocalDateTime.now());
            log.setAction("TURN_OFF");
            log.setStatus("SUCCESS");
            logRepository.save(log);

            return ResponseEntity.ok("Gas valve turned off successfully.");
        } catch (Exception e) {
            return ResponseEntity.status(500).body("Failed to execute command.");
        }
    }
    @PostMapping("/on")
    public ResponseEntity<String> turnGasOn() {
        try {
            mqttService.publishOnCommand();

            GasLog log = new GasLog();
            log.setTimestamp(LocalDateTime.now());
            log.setAction("TURN_ON");
            log.setStatus("SUCCESS");
            logRepository.save(log);

            return ResponseEntity.ok("Gas valve turned on successfully.");
        } catch (Exception e) {
            return ResponseEntity.status(500).body("Failed to execute command.");
        }
    }
    @PostMapping("/reset")
    public ResponseEntity<String> resetGasAlarm() {
        try {
            mqttService.publishResetAlarmCommand();

            return ResponseEntity.ok("Reset command sent.");
        } catch (Exception e) {
            return ResponseEntity.status(500)
                    .body("Failed to send reset command.");
        }
    }
}
