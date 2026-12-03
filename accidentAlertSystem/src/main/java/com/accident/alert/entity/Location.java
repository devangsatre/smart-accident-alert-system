package com.accident.alert.entity;


import jakarta.persistence.*;

import lombok.*;
import java.time.LocalDateTime;

@Entity
@Table(name = "locations")
@Getter
@Setter
@NoArgsConstructor
@AllArgsConstructor
@Builder
public class Location {
    @Id
    @GeneratedValue(strategy = GenerationType.IDENTITY)
    private Long id;

    @ManyToOne(fetch = FetchType.LAZY)
    @JoinColumn(name = "driver_id", nullable = false)
    private Driver driver;

    @Column(nullable = false)
    private Double latitude;

    @Column(nullable = false)
    private Double longitude;

    // Altitude in meters
    @Column
    private Double altitude;

    // Speed in km/h from GPS
    @Column(name = "speed_kmh")
    private Double speedKmh;

    // GPS accuracy radius in meters
    @Column(name = "accuracy_meters")
    private Double accuracyMeters;

    // Heading direction (0–360 degrees)
    @Column
    private Double heading;

    // Human-readable address (reverse geocoded)
    @Column(name = "address")
    private String address;

    // Device ID that sent this location
    @Column(name = "device_id")
    private String deviceId;

    @Column(name = "recorded_at")
    @Builder.Default
    private LocalDateTime recordedAt = LocalDateTime.now();

    @PrePersist
    protected void onCreate() {
        recordedAt = LocalDateTime.now();
    }
}
