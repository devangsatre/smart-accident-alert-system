package com.accident.alert.service;

import com.accident.alert.dto.DriverProfileResponse;
import com.accident.alert.dto.DriverProfileUpdateRequest;
import com.accident.alert.dto.DriverRegisterRequest;
import com.accident.alert.entity.Driver;
import com.accident.alert.exception.DuplicateResourceException;
import com.accident.alert.exception.ResourceNotFoundException;
import com.accident.alert.repository.DriverRepository;
import lombok.RequiredArgsConstructor;
import lombok.extern.slf4j.Slf4j;
import org.springframework.security.crypto.password.PasswordEncoder;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.util.List;

@Slf4j
@Service
@RequiredArgsConstructor
public class DriverService {

    private final DriverRepository driverRepository;
    private final PasswordEncoder passwordEncoder;

    @Transactional
    public Driver registerDriver(DriverRegisterRequest request) {
        log.info("Registering new driver: {}", request.getEmail());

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
                .password(passwordEncoder.encode(request.getPassword()))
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

    public Driver getDriverById(Long id) {
        return driverRepository.findById(id)
                .orElseThrow(() -> new RuntimeException("Driver not found with ID: " + id));
    }

    public Driver getDriverByDeviceId(String deviceId) {
        return driverRepository.findByDeviceId(deviceId)
                .orElseThrow(() -> new RuntimeException("Driver not found with deviceId: " + deviceId));
    }

    public List<Driver> getAllDrivers() {
        return driverRepository.findAll();
    }

    @Transactional
    public Driver deactivateDriver(Long id) {
        Driver driver = getDriverById(id);
        driver.setIsActive(false);
        return driverRepository.save(driver);
    }

    @Transactional
    public Driver updateDriver(Long id, DriverRegisterRequest request) {
        Driver driver = getDriverById(id);

        if (request.getName() != null) driver.setName(request.getName());
        if (request.getVehicleNumber() != null) driver.setVehicleNumber(request.getVehicleNumber());
        if (request.getBloodGroup() != null) driver.setBloodGroup(request.getBloodGroup());

        return driverRepository.save(driver);
    }

    /**
     * The profile of the driver the token belongs to.
     *
     * <p>The id comes from {@code OwnershipGuard.currentDriverId()} in the
     * controller, so there is no driver-supplied id here to get wrong. A token
     * whose driver has since been deleted answers 404 rather than 500, because
     * {@link ResourceNotFoundException} is the type the advice handler knows
     * how to word.
     */
    @Transactional(readOnly = true)
    public DriverProfileResponse getProfile(Long id) {
        Driver driver = driverRepository.findById(id)
                .orElseThrow(() -> new ResourceNotFoundException("Driver", "id", id));

        return DriverProfileResponse.from(driver);
    }

    /**
     * Replaces the editable fields of a driver's profile.
     *
     * <h2>What this method will not touch</h2>
     *
     * Only {@code name}, {@code phone}, {@code vehicleNumber} and
     * {@code bloodGroup} are written. The email, password, device id and
     * active flag are left exactly as they were, and
     * {@link DriverProfileUpdateRequest} has no fields for them in the first
     * place - so this is the second of the two checks that keep a stolen token
     * from turning into an account takeover.
     *
     * <h2>Why the phone number is checked again</h2>
     *
     * {@code phone} is {@code unique = true} on the entity. Saving a duplicate
     * would otherwise fail as a database constraint violation and surface as an
     * opaque 500; checking first turns it into the 409 the registration path
     * also means by "already registered". The query excludes the caller's own
     * row, so re-saving an unchanged phone number is not a conflict with
     * itself.
     *
     * @param id      the authenticated driver, from the token
     * @param request the new editable values
     * @return the profile as stored, so the app shows what the server holds
     *         rather than what it hoped it had sent
     */
    @Transactional
    public DriverProfileResponse updateProfile(Long id, DriverProfileUpdateRequest request) {
        Driver driver = driverRepository.findById(id)
                .orElseThrow(() -> new ResourceNotFoundException("Driver", "id", id));

        String phone = request.getPhone().trim();

        if (driverRepository.existsByPhoneAndIdNot(phone, id)) {
            log.warn("Refused a profile update for driver {}: phone {} is taken.", id, phone);
            throw new DuplicateResourceException("Phone already registered: " + phone);
        }

        driver.setName(request.getName().trim());
        driver.setPhone(phone);
        driver.setVehicleNumber(blankToNull(request.getVehicleNumber()));
        driver.setBloodGroup(blankToNull(request.getBloodGroup()));

        Driver saved = driverRepository.save(driver);
        log.info("Profile updated for driver {}", id);

        return DriverProfileResponse.from(saved);
    }

    /**
     * Treats an empty or whitespace-only optional field as "not set".
     *
     * <p>The app sends "" when the driver clears an optional text box, and a
     * blank string stored in the database would render as an empty row instead
     * of the "not provided" state it means.
     */
    private static String blankToNull(String value) {
        if (value == null) {
            return null;
        }
        String trimmed = value.trim();
        return trimmed.isEmpty() ? null : trimmed;
    }
}
