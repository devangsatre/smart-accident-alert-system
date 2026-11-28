package com.accident.alert.service;

import com.accident.alert.dto.DriverRegisterRequest;
import com.accident.alert.entity.Driver;
import com.accident.alert.repository.DriverRepository;
import lombok.RequiredArgsConstructor;
import lombok.extern.slf4j.Slf4j;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.util.List;

@Slf4j
@Service
@RequiredArgsConstructor
public class DriverService {

    private final DriverRepository driverRepository;

    /**
     * Register a new driver.
     * Validates uniqueness of email, phone, and deviceId.
     */
    @Transactional
    public Driver registerDriver(DriverRegisterRequest request) {
        log.info("Registering new driver: {}", request.getEmail());

        // Check duplicates
        if (driverRepository.existsByEmail(request.getEmail())) {
            throw new RuntimeException("Email already registered: " + request.getEmail());
        }
        if (driverRepository.existsByPhone(request.getPhone())) {
            throw new RuntimeException("Phone already registered: " + request.getPhone());
        }
        if (driverRepository.existsByDeviceId(request.getDeviceId())) {
            throw new RuntimeException("Device ID already registered: " + request.getDeviceId());
        }

        Driver driver = Driver.builder()
                .name(request.getName())
                .email(request.getEmail())
                .phone(request.getPhone())
                .deviceId(request.getDeviceId())
                .vehicleNumber(request.getVehicleNumber())
                .bloodGroup(request.getBloodGroup())
                .isActive(true)
                .build();

        Driver saved = driverRepository.save(driver);
        log.info("Driver registered successfully. ID: {}", saved.getId());
        return saved;
    }

    /**
     * Get driver by ID.
     */
    public Driver getDriverById(Long id) {
        return driverRepository.findById(id)
                .orElseThrow(() -> new RuntimeException("Driver not found with ID: " + id));
    }

    /**
     * Get driver by device ID (used by mobile/IoT device at startup).
     */
    public Driver getDriverByDeviceId(String deviceId) {
        return driverRepository.findByDeviceId(deviceId)
                .orElseThrow(() -> new RuntimeException("Driver not found with deviceId: " + deviceId));
    }

    /**
     * Get all registered drivers.
     */
    public List<Driver> getAllDrivers() {
        return driverRepository.findAll();
    }

    /**
     * Deactivate a driver account.
     */
    @Transactional
    public Driver deactivateDriver(Long id) {
        Driver driver = getDriverById(id);
        driver.setIsActive(false);
        return driverRepository.save(driver);
    }

    /**
     * Update driver profile.
     */
    @Transactional
    public Driver updateDriver(Long id, DriverRegisterRequest request) {
        Driver driver = getDriverById(id);

        // Update only non-null fields
        if (request.getName() != null) driver.setName(request.getName());
        if (request.getVehicleNumber() != null) driver.setVehicleNumber(request.getVehicleNumber());
        if (request.getBloodGroup() != null) driver.setBloodGroup(request.getBloodGroup());

        return driverRepository.save(driver);
    }
}
