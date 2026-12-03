package com.accident.alert.repository;

import com.accident.alert.entity.EmergencyContact;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.stereotype.Repository;

import java.util.List;

@Repository
public interface EmergencyContactRepository extends JpaRepository<EmergencyContact , Long> {

    // Get all active contacts for a driver, ordered by priority
    List<EmergencyContact> findByDriverIdAndIsActiveTrueOrderByPriorityAsc(Long driverId);

    // Get all contacts for a driver
    List<EmergencyContact> findByDriverId(Long driverId);

    // Check if contact already exists
    boolean existsByDriverIdAndContactPhone(Long driverId, String phone);

    // Delete all contacts for a driver
    void deleteByDriverId(Long driverId);
}
