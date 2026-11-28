package com.accident.alert.service;

import com.accident.alert.entity.Accident;
import com.accident.alert.entity.Accident.AccidentSeverity;
import com.accident.alert.entity.EmergencyContact;
import com.accident.alert.repository.EmergencyContactRepository;
import lombok.RequiredArgsConstructor;
import lombok.extern.slf4j.Slf4j;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.stereotype.Service;

import java.util.List;

/**
 * Alert Service — Emergency Dispatcher
 *
 * TWO MODES depending on driver response:
 *
 * ┌──────────────────────────────────────────────────────────────┐
 * │  MODE 1: sendInfoAlertOnly()    → Driver said "I AM OK"      │
 * │    ✅ SMS  to all contacts  (accident info)                   │
 * │    ✅ Email to all contacts (accident info)                   │
 * │    ❌ NO ambulance call                                       │
 * │    ❌ NO voice call to contacts                               │
 * ├──────────────────────────────────────────────────────────────┤
 * │  MODE 2: sendFullEmergencyAlert() → No response / Need help  │
 * │    ✅ SMS  to all contacts  (emergency)                       │
 * │    ✅ Email to all contacts (emergency)                       │
 * │    ✅ Auto-call Ambulance   (voice message)                   │
 * │    ✅ Auto-call top 2 contacts on HIGH severity               │
 * └──────────────────────────────────────────────────────────────┘
 */
@Slf4j
@Service
@RequiredArgsConstructor
public class AlertService {


    private final EmergencyContactRepository contactRepository;
    private final TwilioService twilioService;
    private final EmailAlertService emailAlertService;

    @Value("${whatsapp.contacts-count:2}")
    private int whatsAppContactsCount;

    // ================================================================
    //  MODE 1 — DRIVER IS OK → Info only, NO ambulance
    // ================================================================

    /**
     * Driver said "I am OK" — accident still happened,
     * so contacts are notified with info (SMS + Email).
     * Ambulance is NOT called.
     */
    public void sendInfoAlertOnly(Accident accident) {
        log.info("ℹ️  INFO ALERT — Driver is OK. Sending accident info to contacts (no ambulance).");
        log.info("   Accident ID: {} | Driver: {}", accident.getId(), accident.getDriver().getName());

        List<EmergencyContact> contacts = getActiveContacts(accident);
        if (contacts.isEmpty()) {
            log.warn("⚠️  No emergency contacts found for Driver ID: {}", accident.getDriver().getId());
            return;
        }

        // SMS with accident info (clearly states driver is OK)
        sendInfoSmsToAllContacts(contacts, accident);

        // Email with accident info (clearly states driver is OK)
        sendEmailToAllContacts(contacts, accident);

        // WhatsApp to top-priority contacts
        sendInfoWhatsAppToTopContacts(contacts, accident);

        log.info("✅ Info alerts dispatched for Accident ID: {}", accident.getId());
    }

    // ================================================================
    //  MODE 2 — FULL EMERGENCY → SMS + Email + Ambulance Call
    // ================================================================

    /**
     * Full emergency alert — driver did NOT respond or needs help.
     * Sends SMS + Email to all contacts AND calls the ambulance.
     */
    public void sendFullEmergencyAlert(Accident accident) {
        log.warn("==================================================");
        log.warn("🚨 FULL EMERGENCY ALERT");
        log.warn("   Accident ID : {}", accident.getId());
        log.warn("   Driver      : {}", accident.getDriver().getName());
        log.warn("   Phone       : {}", accident.getDriver().getPhone());
        log.warn("   Severity    : {}", accident.getSeverity());
        log.warn("   Impact      : {} m/s²", accident.getImpactMagnitude());
        log.warn("   GPS         : {}, {}", accident.getLatitude(), accident.getLongitude());
        log.warn("==================================================");

        List<EmergencyContact> contacts = getActiveContacts(accident);
        if (contacts.isEmpty()) {
            log.warn("⚠️  No emergency contacts for Driver ID: {}", accident.getDriver().getId());
        }

        // STEP 1: SMS emergency alert to all contacts
        sendEmergencySmsToAllContacts(contacts, accident);

        // STEP 2: Email emergency alert to contacts with email
        sendEmailToAllContacts(contacts, accident);

        // STEP 3: WhatsApp emergency alert to top-priority contacts
        sendEmergencyWhatsAppToTopContacts(contacts, accident);

        // STEP 4: Auto-call ambulance (always on full emergency)
        callAmbulance(accident);

        // STEP 5: Auto-call top 2 contacts if HIGH severity
        if (accident.getSeverity() == AccidentSeverity.HIGH) {
            callTopContacts(contacts, accident);
        }

        log.info("✅ Full emergency alerts dispatched for Accident ID: {}", accident.getId());
    }

    // ================================================================
    //  SMS SENDERS
    // ================================================================

    /**
     * SMS for when driver is OK — informs contacts about the accident
     * but reassures them the driver is safe.
     */
    private void sendInfoSmsToAllContacts(List<EmergencyContact> contacts, Accident accident) {
        log.info("📱 Sending INFO SMS to {} contact(s)...", contacts.size());
        for (EmergencyContact contact : contacts) {
            log.info("   → Info SMS to: {} ({})", contact.getContactName(), contact.getContactPhone());
            twilioService.sendInfoSmsAlert(contact.getContactPhone(), accident);
        }
    }

    /**
     * SMS for full emergency — urgent tone, requests immediate help.
     */
    private void sendEmergencySmsToAllContacts(List<EmergencyContact> contacts, Accident accident) {
        log.info("📱 Sending EMERGENCY SMS to {} contact(s)...", contacts.size());
        for (EmergencyContact contact : contacts) {
            log.info("   → Emergency SMS to: {} ({})", contact.getContactName(), contact.getContactPhone());
            twilioService.sendEmergencySmsAlert(contact.getContactPhone(), accident);
        }
    }

    // ================================================================
    //  WHATSAPP SENDERS — top-priority contacts only (default: 2)
    // ================================================================

    private void sendInfoWhatsAppToTopContacts(List<EmergencyContact> contacts, Accident accident) {
        log.info("💬 Sending INFO WhatsApp to top {} contact(s)...", whatsAppContactsCount);
        contacts.stream().limit(whatsAppContactsCount).forEach(contact -> {
            log.info("   → Info WhatsApp to: {} ({})", contact.getContactName(), contact.getContactPhone());
            twilioService.sendInfoWhatsAppAlert(contact.getContactPhone(), accident);
        });
    }

    private void sendEmergencyWhatsAppToTopContacts(List<EmergencyContact> contacts, Accident accident) {
        log.info("💬 Sending EMERGENCY WhatsApp to top {} contact(s)...", whatsAppContactsCount);
        contacts.stream().limit(whatsAppContactsCount).forEach(contact -> {
            log.info("   → Emergency WhatsApp to: {} ({})", contact.getContactName(), contact.getContactPhone());
            twilioService.sendEmergencyWhatsAppAlert(contact.getContactPhone(), accident);
        });
    }

    // ================================================================
    //  EMAIL SENDER (shared — email service handles tone internally)
    // ================================================================

    private void sendEmailToAllContacts(List<EmergencyContact> contacts, Accident accident) {
        long count = contacts.stream()
                .filter(c -> c.getContactEmail() != null && !c.getContactEmail().isBlank())
                .count();
        log.info("📧 Sending email to {} contact(s)...", count);

        for (EmergencyContact contact : contacts) {
            if (contact.getContactEmail() != null && !contact.getContactEmail().isBlank()) {
                log.info("   → Email to: {} ({})", contact.getContactName(), contact.getContactEmail());
                emailAlertService.sendEmailAlert(contact, accident); // @Async background
            }
        }
    }

    // ================================================================
    //  AMBULANCE + CONTACT CALLS
    // ================================================================

    private void callAmbulance(Accident accident) {
        log.warn("🚑 Auto-calling ambulance number...");
        twilioService.callAmbulance(accident);
    }

    private void callTopContacts(List<EmergencyContact> contacts, Accident accident) {
        log.warn("📞 HIGH severity — calling top 2 emergency contacts...");
        contacts.stream().limit(2).forEach(contact -> {
            log.info("   → Calling: {} ({})", contact.getContactName(), contact.getContactPhone());
            twilioService.callEmergencyContact(contact.getContactPhone(), accident);
        });
    }

    // ================================================================
    //  HELPER
    // ================================================================

    private List<EmergencyContact> getActiveContacts(Accident accident) {
        return contactRepository
                .findByDriverIdAndIsActiveTrueOrderByPriorityAsc(accident.getDriver().getId());
    }
}