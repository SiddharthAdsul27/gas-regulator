package com.tinkering.gas.repository;

import com.tinkering.gas.entity.GasLog;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.stereotype.Repository;

import java.util.List;

@Repository
public interface GasLogRepository extends JpaRepository<GasLog, Long> {
    // Basic CRUD methods like save(), findById(), and findAll() are included automatically by JpaRepository.

    // Optional helper method to fetch recent events ordered by timestamp:
    List<GasLog> findAllByOrderByTimestampDesc();
}