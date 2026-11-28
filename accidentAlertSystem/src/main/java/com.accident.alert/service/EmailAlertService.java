package com.accident.alert.service;


import com.accident.alert.entity.Accident;
import com.accident.alert.entity.AlertChannel;
import com.accident.alert.entity.EmergencyContact;
import jakarta.mail.MessagingException;
import jakarta.mail.internet.MimeMessage;
import lombok.RequiredArgsConstructor;
import lombok.extern.slf4j.Slf4j;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.mail.javamail.JavaMailSender;
import org.springframework.mail.javamail.MimeMessageHelper;
import org.springframework.scheduling.annotation.Async;
import org.springframework.stereotype.Service;

import java.time.format.DateTimeFormatter;

/**
 * Email Alert Service
 *
 * Sends a rich HTML email to emergency contacts when an accident is confirmed.
 *
 * Email contains:
 *   - Driver name, phone, vehicle, blood group
 *   - Accident severity + impact force
 *   - Live Google Maps location link (clickable button)
 *   - Timestamp of accident
 *   - Advice to call ambulance
 *
 * Setup:
 *   1. Enable 2-Factor Authentication on your Gmail account
 *   2. Go to: Google Account → Security → App Passwords
 *   3. Generate an App Password for "Mail"
 *   4. Paste the 16-character password into application.properties
 *      → spring.mail.password=xxxx xxxx xxxx xxxx
 */
@Slf4j
@Service
@RequiredArgsConstructor
public class EmailAlertService {

    private final JavaMailSender mailSender;

    /**
     * Records what each email attempt did.
     *
     * Held here rather than in `AlertService` because email is the one channel
     * that is dispatched asynchronously: by the time the send finishes,
     * `AlertService` has long since returned, so the only component still
     * running is this one. Recording here is what keeps an emailed contact from
     * being the one recipient the status screen never mentions.
     */
    private final AlertDeliveryTracker deliveryTracker;

    @Value("${app.mail.from-address}")
    private String fromAddress;

    @Value("${app.mail.from-name}")
    private String fromName;

    // ================================================================
    //  SEND EMAIL TO EMERGENCY CONTACT
    // ================================================================

    /**
     * Sends one contact's email in the background and records the outcome.
     *
     * Marked {@code @Async} so a slow SMTP server cannot hold up the emergency
     * dispatch - the SMS and the ambulance call must not wait on Gmail, and the
     * endpoint that triggered all of it must still answer. The cost of that
     * choice is that the caller cannot know the result, which is exactly why
     * the recording happens here rather than in the caller: the delivery row is
     * written by whichever thread actually finished the send.
     *
     * [accidentId] is passed rather than read from [accident] because this runs
     * on another thread after the request's transaction has closed; a plain
     * value cannot fail to load later.
     */
    @Async
    public void sendEmailAlertAndRecord(Long accidentId, EmergencyContact contact, Accident accident) {
        DeliveryOutcome outcome = deliverEmailAlert(contact, accident);

        deliveryTracker.recordAttempt(
                accidentId,
                AlertChannel.EMAIL,
                contact.getContactEmail(),
                outcome
        );
    }

    /**
     * Sends one contact's email and reports what happened, synchronously.
     *
     * Not annotated {@code @Async} - it is the piece the asynchronous wrapper
     * calls, and it is also usable directly (and testably) where the caller does
     * want to wait for the result.
     *
     * A missing address is reported as {@link DeliveryOutcome#skipped} rather
     * than as a failure: a contact with only a phone number has not broken
     * anything, and calling that a failure would put a red mark against a person
     * who was reachable by SMS all along.
     */
    public DeliveryOutcome deliverEmailAlert(EmergencyContact contact, Accident accident) {
        if (contact.getContactEmail() == null || contact.getContactEmail().isBlank()) {
            log.info("📧 No email for contact {}. Skipping email alert.", contact.getContactName());
            return DeliveryOutcome.skipped("This contact has no email address on file.");
        }

        try {
            MimeMessage mimeMessage = mailSender.createMimeMessage();
            MimeMessageHelper helper = new MimeMessageHelper(mimeMessage, true, "UTF-8");

            // From, To, Subject
            helper.setFrom(fromAddress, fromName);
            helper.setTo(contact.getContactEmail());
            helper.setSubject("🚨 ACCIDENT ALERT — " + accident.getDriver().getName()
                    + " needs emergency help!");

            // Build and set HTML body
            String htmlBody = buildHtmlEmailBody(contact, accident);
            helper.setText(htmlBody, true); // true = isHtml

            mailSender.send(mimeMessage);
            log.info("📧 Email alert sent to: {} ({})",
                    contact.getContactName(), contact.getContactEmail());

            return DeliveryOutcome.sent("The mail server accepted the message.");

        } catch (MessagingException e) {
            log.error("❌ Failed to send email to {}: {}", contact.getContactEmail(), e.getMessage());
            return DeliveryOutcome.failed(e.getMessage());
        } catch (Exception e) {
            log.error("❌ Unexpected email error for {}: {}", contact.getContactEmail(), e.getMessage());
            return DeliveryOutcome.failed(e.getMessage());
        }
    }

    // ================================================================
    //  HTML EMAIL TEMPLATE
    // ================================================================

    /**
     * Builds a complete HTML email with inline CSS styling.
     * No external dependencies — works in all email clients.
     */
    private String buildHtmlEmailBody(EmergencyContact contact, Accident accident) {

        String mapsLink = String.format(
                "https://maps.google.com/?q=%s,%s",
                accident.getLatitude(), accident.getLongitude()
        );

        String address = accident.getLocationAddress() != null
                ? accident.getLocationAddress() : "Location unavailable";

        String vehicle = accident.getDriver().getVehicleNumber() != null
                ? accident.getDriver().getVehicleNumber() : "N/A";

        String blood = accident.getDriver().getBloodGroup() != null
                ? accident.getDriver().getBloodGroup() : "Unknown";

        String severityColor = switch (accident.getSeverity()) {
            case HIGH   -> "#dc2626"; // Red
            case MEDIUM -> "#ea580c"; // Orange
            case LOW    -> "#ca8a04"; // Yellow
        };

        String detectedAt = accident.getDetectedAt() != null
                ? accident.getDetectedAt().format(DateTimeFormatter.ofPattern("dd MMM yyyy, hh:mm:ss a"))
                : "Unknown time";

        return """
            <!DOCTYPE html>
            <html>
            <head>
              <meta charset="UTF-8">
              <meta name="viewport" content="width=device-width, initial-scale=1.0">
            </head>
            <body style="margin:0;padding:0;background-color:#f3f4f6;font-family:Arial,sans-serif;">
              <table width="100%%" cellpadding="0" cellspacing="0" style="background:#f3f4f6;padding:30px 0;">
                <tr>
                  <td align="center">
                    <table width="600" cellpadding="0" cellspacing="0" style="background:#ffffff;border-radius:12px;overflow:hidden;box-shadow:0 4px 20px rgba(0,0,0,0.1);">
 
                      <!-- HEADER -->
                      <tr>
                        <td style="background:#dc2626;padding:30px 40px;text-align:center;">
                          <h1 style="margin:0;color:#ffffff;font-size:28px;letter-spacing:1px;">🚨 ACCIDENT ALERT</h1>
                          <p style="margin:8px 0 0;color:#fecaca;font-size:14px;">Smart Accident Alert System — Automatic Emergency Notification</p>
                        </td>
                      </tr>
 
                      <!-- GREETING -->
                      <tr>
                        <td style="padding:30px 40px 10px;">
                          <p style="margin:0;font-size:16px;color:#374151;">
                            Dear <strong>%s</strong>,
                          </p>
                          <p style="margin:12px 0 0;font-size:15px;color:#374151;line-height:1.6;">
                            Our system has automatically detected that <strong>%s</strong> has been involved
                            in a road accident. Please take immediate action.
                          </p>
                        </td>
                      </tr>
 
                      <!-- SEVERITY BADGE -->
                      <tr>
                        <td style="padding:20px 40px 10px;">
                          <div style="background:%s;border-radius:8px;padding:16px 24px;text-align:center;">
                            <p style="margin:0;color:#ffffff;font-size:20px;font-weight:bold;letter-spacing:2px;">
                              SEVERITY: %s
                            </p>
                            <p style="margin:6px 0 0;color:rgba(255,255,255,0.85);font-size:14px;">
                              Impact Force: %.1f m/s²
                            </p>
                          </div>
                        </td>
                      </tr>
 
                      <!-- DRIVER INFO TABLE -->
                      <tr>
                        <td style="padding:20px 40px 10px;">
                          <h3 style="margin:0 0 14px;color:#111827;font-size:16px;border-bottom:2px solid #e5e7eb;padding-bottom:8px;">
                            👤 Driver Information
                          </h3>
                          <table width="100%%" cellpadding="8" cellspacing="0" style="border-collapse:collapse;">
                            <tr style="background:#f9fafb;">
                              <td style="font-size:14px;color:#6b7280;width:40%%;border-bottom:1px solid #e5e7eb;">Full Name</td>
                              <td style="font-size:14px;color:#111827;font-weight:bold;border-bottom:1px solid #e5e7eb;">%s</td>
                            </tr>
                            <tr>
                              <td style="font-size:14px;color:#6b7280;border-bottom:1px solid #e5e7eb;">Phone</td>
                              <td style="font-size:14px;color:#111827;border-bottom:1px solid #e5e7eb;">%s</td>
                            </tr>
                            <tr style="background:#f9fafb;">
                              <td style="font-size:14px;color:#6b7280;border-bottom:1px solid #e5e7eb;">Vehicle No.</td>
                              <td style="font-size:14px;color:#111827;border-bottom:1px solid #e5e7eb;">%s</td>
                            </tr>
                            <tr>
                              <td style="font-size:14px;color:#6b7280;border-bottom:1px solid #e5e7eb;">Blood Group</td>
                              <td style="font-size:14px;color:#dc2626;font-weight:bold;border-bottom:1px solid #e5e7eb;">%s</td>
                            </tr>
                            <tr style="background:#f9fafb;">
                              <td style="font-size:14px;color:#6b7280;">Detected At</td>
                              <td style="font-size:14px;color:#111827;">%s</td>
                            </tr>
                          </table>
                        </td>
                      </tr>
 
                      <!-- ACCIDENT LOCATION -->
                      <tr>
                        <td style="padding:20px 40px 10px;">
                          <h3 style="margin:0 0 14px;color:#111827;font-size:16px;border-bottom:2px solid #e5e7eb;padding-bottom:8px;">
                            📍 Accident Location
                          </h3>
                          <p style="margin:0;font-size:14px;color:#374151;line-height:1.6;">%s</p>
                          <p style="margin:6px 0 0;font-size:13px;color:#6b7280;">
                            GPS: %.6f, %.6f
                          </p>
                        </td>
                      </tr>
 
                      <!-- MAPS BUTTON -->
                      <tr>
                        <td style="padding:16px 40px 20px;text-align:center;">
                          <a href="%s" style="display:inline-block;background:#1d4ed8;color:#ffffff;text-decoration:none;padding:14px 36px;border-radius:8px;font-size:15px;font-weight:bold;letter-spacing:0.5px;">
                            📍 Open Live Location in Google Maps
                          </a>
                        </td>
                      </tr>
 
                      <!-- ACTION STEPS -->
                      <tr>
                        <td style="padding:10px 40px 20px;">
                          <div style="background:#fef3c7;border-left:4px solid #f59e0b;border-radius:4px;padding:16px 20px;">
                            <p style="margin:0;font-size:14px;color:#92400e;font-weight:bold;">⚠️ Immediate Actions Required:</p>
                            <ul style="margin:10px 0 0;padding-left:20px;color:#78350f;font-size:14px;line-height:2;">
                              <li>Call <strong>112</strong> (National Emergency) immediately</li>
                              <li>Share the Google Maps link with emergency services</li>
                              <li>Rush to the accident location</li>
                              <li>Inform the nearest hospital — Blood Group: <strong>%s</strong></li>
                            </ul>
                          </div>
                        </td>
                      </tr>
 
                      <!-- FOOTER -->
                      <tr>
                        <td style="background:#f9fafb;padding:20px 40px;text-align:center;border-top:1px solid #e5e7eb;">
                          <p style="margin:0;font-size:12px;color:#9ca3af;">
                            This is an automated alert sent by the Smart Accident Alert System.<br>
                            You are receiving this because you are a registered emergency contact for %s.
                          </p>
                        </td>
                      </tr>
 
                    </table>
                  </td>
                </tr>
              </table>
            </body>
            </html>
            """.formatted(
                contact.getContactName(),           // Dear [name]
                accident.getDriver().getName(),     // Greeting line
                severityColor,                      // Severity badge background
                accident.getSeverity(),             // SEVERITY text
                accident.getImpactMagnitude(),      // Impact force
                accident.getDriver().getName(),     // Table: name
                accident.getDriver().getPhone(),    // Table: phone
                vehicle,                            // Table: vehicle
                blood,                              // Table: blood group
                detectedAt,                         // Table: time
                address,                            // Location text
                accident.getLatitude(),             // GPS lat
                accident.getLongitude(),            // GPS lon
                mapsLink,                           // Maps button href
                blood,                              // Action: blood group
                accident.getDriver().getName()      // Footer: driver name
        );
    }
}
