package com.accident.alert.controller;

import com.accident.alert.dto.ApiResponse;
import com.accident.alert.dto.DriverProfileResponse;
import com.accident.alert.dto.DriverProfileUpdateRequest;
import com.accident.alert.dto.DriverRegisterRequest;
import com.accident.alert.entity.Driver;
import com.accident.alert.security.OwnershipGuard;
import com.accident.alert.service.DriverService;
import jakarta.validation.Valid;
import lombok.RequiredArgsConstructor;
import lombok.extern.slf4j.Slf4j;
import org.springframework.http.HttpStatus;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.*;

import java.util.List;

@Slf4j
@RestController
@RequestMapping("/api/driver")
@RequiredArgsConstructor
@CrossOrigin(origins = "*")
public class DriverController {

    private final DriverService driverService;

    /**
     * Decides which driver a request is allowed to act for.
     *
     * <p>ANALYSIS.md F5: a profile carries a name, email address and phone
     * number. Registration is open, so without this any account could walk the
     * id space and harvest every driver's contact details.
     */
    private final OwnershipGuard ownershipGuard;

    /**
     * POST /api/driver/register
     * Register a new driver in the system.
     *
     * Request body:
     * {
     *   "name": "Rahul Sharma",
     *   "email": "rahul@gmail.com",
     *   "phone": "9876543210",
     *   "deviceId": "MOBILE-ABC123",
     *   "vehicleNumber": "MH-12-AB-1234",
     *   "bloodGroup": "B+"
     * }
     */
    @PostMapping("/register")
    public ResponseEntity<ApiResponse<Driver>> registerDriver(
            @Valid @RequestBody DriverRegisterRequest request) {

        log.info("POST /api/driver/register → {}", request.getEmail());
        Driver driver = driverService.registerDriver(request);
        return ResponseEntity
                .status(HttpStatus.CREATED)
                .body(ApiResponse.success("Driver registered successfully", driver));
    }

    /**
     * GET /api/driver/{id}
     * Get driver profile by ID.
     */
    @GetMapping("/{id}")
    public ResponseEntity<ApiResponse<Driver>> getDriverById(@PathVariable Long id) {
        log.info("GET /api/driver/{}", id);

        ownershipGuard.requireDriver(id);

        Driver driver = driverService.getDriverById(id);
        return ResponseEntity.ok(ApiResponse.success("Driver found", driver));
    }

    /**
     * GET /api/driver/device/{deviceId}
     * Get driver by their mobile/IoT device ID.
     * Called by mobile app on startup to verify registration.
     *
     * <p>The ownership check runs on the record the lookup actually found, not
     * on anything the caller supplied. A device id is easier to guess than a
     * driver id - it is printed by the app and often a stable handset
     * identifier - so resolving it unguarded would hand out a name, email
     * address and phone number for any id somebody could think of.
     */
    @GetMapping("/device/{deviceId}")
    public ResponseEntity<ApiResponse<Driver>> getDriverByDeviceId(@PathVariable String deviceId) {
        log.info("GET /api/driver/device/{}", deviceId);

        Driver driver = driverService.getDriverByDeviceId(deviceId);
        ownershipGuard.requireDriver(driver.getId());

        return ResponseEntity.ok(ApiResponse.success("Driver found", driver));
    }

    /**
     * GET /api/driver/all
     *
     * <p>Was "all registered drivers (admin/testing use)". There is no admin
     * role in this service, so that meant any account could page through every
     * driver's name, unique email address and phone number - a harvestable
     * directory of everyone using the system, since registration is open and
     * unverified (ANALYSIS.md F5).
     *
     * <p>It now answers only the caller's own profile. The path and the response
     * envelope are unchanged, so nothing that reads it breaks; what changed is
     * that it stops being a way to enumerate other people.
     */
    @GetMapping("/all")
    public ResponseEntity<ApiResponse<List<Driver>>> getAllDrivers() {
        Long actingDriverId = ownershipGuard.currentDriverId();
        log.info("GET /api/driver/all → scoped to acting driver {}", actingDriverId);

        Driver driver = driverService.getDriverById(actingDriverId);
        return ResponseEntity.ok(ApiResponse.success("Found 1 driver(s)", List.of(driver)));
    }

    /**
     * PUT /api/driver/{id}
     * Update driver profile (name, vehicle number, blood group).
     */
    @PutMapping("/{id}")
    public ResponseEntity<ApiResponse<Driver>> updateDriver(
            @PathVariable Long id,
            @RequestBody DriverRegisterRequest request) {

        log.info("PUT /api/driver/{}", id);

        ownershipGuard.requireDriver(id);

        Driver updated = driverService.updateDriver(id, request);
        return ResponseEntity.ok(ApiResponse.success("Driver updated successfully", updated));
    }

    /**
     * GET /api/driver/me
     * The signed-in driver's own profile.
     *
     * <h2>Why there is no id in the path</h2>
     *
     * ANALYSIS.md F5: every other driver endpoint takes an id, and each one has
     * to remember to call {@code ownershipGuard} before using it. A profile is
     * a name, an email address and a phone number, so a single forgotten check
     * would turn this into a way to read any driver's contact details. Taking
     * the id from the token instead means there is no id to forget about: the
     * only record this can return is the caller's, by construction.
     *
     * <p>Answers 401 through the security chain when no token is presented, and
     * 404 when the token's driver no longer exists.
     */
    @GetMapping("/me")
    public ResponseEntity<ApiResponse<DriverProfileResponse>> getMyProfile() {
        Long actingDriverId = ownershipGuard.currentDriverId();
        log.info("GET /api/driver/me → driver {}", actingDriverId);

        DriverProfileResponse profile = driverService.getProfile(actingDriverId);
        return ResponseEntity.ok(ApiResponse.success("Profile found", profile));
    }

    /**
     * PUT /api/driver/me
     * Replace the editable fields of the signed-in driver's own profile.
     *
     * <p>Same reasoning as {@link #getMyProfile()}: the id comes from the token,
     * so a body naming another driver could not redirect the write even if it
     * carried the field - which {@link DriverProfileUpdateRequest} does not have
     * in the first place.
     *
     * <p>Returns the profile as stored rather than echoing the request, so the
     * app shows what the server holds. 400 for a rejected field (blank name, a
     * phone that is not 10 digits, an unrecognised blood group) and 409 when the
     * phone number already belongs to somebody else.
     */
    @PutMapping("/me")
    public ResponseEntity<ApiResponse<DriverProfileResponse>> updateMyProfile(
            @Valid @RequestBody DriverProfileUpdateRequest request) {

        Long actingDriverId = ownershipGuard.currentDriverId();
        log.info("PUT /api/driver/me → driver {}", actingDriverId);

        DriverProfileResponse updated =
                driverService.updateProfile(actingDriverId, request);

        return ResponseEntity.ok(
                ApiResponse.success("Profile updated successfully", updated));
    }

    /**
     * DELETE /api/driver/{id}/deactivate
     * Soft-delete: deactivate driver account.
     */
    @DeleteMapping("/{id}/deactivate")
    public ResponseEntity<ApiResponse<Driver>> deactivateDriver(@PathVariable Long id) {
        log.info("DELETE /api/driver/{}/deactivate", id);

        // Deactivating another driver's account would lock a stranger out of
        // their own emergency contacts.
        ownershipGuard.requireDriver(id);

        Driver driver = driverService.deactivateDriver(id);
        return ResponseEntity.ok(ApiResponse.success("Driver deactivated", driver));
    }
}
