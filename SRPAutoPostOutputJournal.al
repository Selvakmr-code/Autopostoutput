// ============================================================
// FILE   : SRPAutoPostOutputJournal.al
// OBJECT : Codeunit 80102  "SRP Auto Post Output Journal"
// PURPOSE: Automatically processes Output Journal lines from the
//          OUTPUT / TIMECARD batch.
//
// HOW TO SCHEDULE:
//   Add this codeunit to a Job Queue Entry in BC.
//   Set "Object Type to Run" = Codeunit, "Object ID" = 80102.
//   Set recurrence to every 30 minutes (or as needed).
//
// PROCESS ORDER:
//   1. Read   – Filter Item Journal Line by OUTPUT / TIMECARD
//   2. Check  – Pre-validate every line BEFORE any posting
//   3. Post   – Post only valid lines, ONE BY ONE
//   4. Consume– ProcessRelatedConsumption() only after success
//   5. Summary– Build full summary; SendNotification() placeholder
//
// IMPORTANT RULES:
//   - One bad line never stops the whole run.
//   - Consumption is never attempted before its output line posts.
//   - All errors are captured and included in the summary.
//
// NOTE ON NAMESPACES:
//   This file references standard BC objects ("Item Journal Line",
//   "Item", "Item Jnl.-Post Line") by their quoted names.
//   After you run "AL: Download Symbols" in VS Code, the compiler
//   will resolve them automatically. If you see namespace errors,
//   add the following using statements at the top:
//
//     using Microsoft.Inventory.Journal;   // Item Journal Line
//     using Microsoft.Inventory.Item;      // Item
//
// ============================================================
namespace DefaultPublisher.Autopostoutput;

using Microsoft.Inventory.Journal;   // Item Journal Line (Table 83)
using Microsoft.Inventory.Item;      // Item (Table 27)
using Microsoft.Inventory.Posting;   // Item Jnl.-Post Line (Codeunit 22)

codeunit 80102 "SRP Auto Post Output Journal"
{
    // Subtype = Normal allows this codeunit to be called from
    // Job Queue and also directly from code/test pages.
    Subtype = Normal;

    // ============================================================
    // JOB QUEUE ENTRY POINT
    // BC Job Queue calls the OnRun trigger.
    // ============================================================
    trigger OnRun()
    begin
        RunAutoPost();
    end;

    // ============================================================
    // CODEUNIT-LEVEL VARIABLES
    // These are shared across all procedures within one run.
    // ============================================================
    var
        // Persistent error log – written to the DB each run
        ErrorLog: Record "SRP Output Post Error Log";

        // Run log – one row written per completed run
        RunLog: Record "SRP Auto Post Run Log";

        // Timestamp captured at the start of each run
        RunDateTime: DateTime;

        // Run counters
        TotalLinesFound: Integer;
        TotalValidLines: Integer;
        TotalPostedLines: Integer;
        TotalErrorLines: Integer;

        // Auto-incrementing key for TempErrorLog entries
        NextEntryNo: Integer;

        // List of Line No. values that passed pre-validation.
        // Only these are sent to the posting phase.
        ValidLineNos: List of [Integer];

        // ---- Journal identifiers ----
        // Change these two labels if your template or batch names differ.
        OutputTemplateName: Label 'OUTPUT', Locked = true;
        TimecardBatchName: Label 'TIMECARD', Locked = true;

        // ---- Stage labels for error log ----
        StageValidation: Label 'Validation', Locked = true;
        StagePosting: Label 'Posting', Locked = true;

    // ============================================================
    // PROCEDURE: RunAutoPost
    // Public – main controller for the whole run.
    // Called by OnRun (Job Queue) or directly from other code.
    //
    // Sequence:
    //   A. Initialize
    //   B+C. Read lines and pre-validate  → ReadJournalLines()
    //   D.   Post valid lines             → PostValidLines()
    //   E.   Write run log row            → WriteRunLog()
    // ============================================================
    procedure RunAutoPost()
    begin
        // ---- A: Initialize ----
        RunDateTime := CurrentDateTime();
        TotalLinesFound := 0;
        TotalValidLines := 0;
        TotalPostedLines := 0;
        TotalErrorLines := 0;
        // Seed NextEntryNo from the last DB entry so we never reuse a key
        NextEntryNo := 0;
        if ErrorLog.FindLast() then
            NextEntryNo := ErrorLog."Entry No.";
        Clear(ValidLineNos);

        // ---- B + C: Read all lines, pre-validate each one ----
        ReadJournalLines();

        // ---- D: Post only the lines that passed pre-validation ----
        PostValidLines();

        // ---- E: Write one row to the Run Log ----
        WriteRunLog();
    end;

    // ============================================================
    // PROCEDURE: WriteRunLog
    // Writes one row to "SRP Auto Post Run Log" after each run.
    // View the log from the BC Tell Me bar: "SRP Auto Post Run Log"
    // ============================================================
    local procedure WriteRunLog()
    var
        NextRunEntryNo: Integer;
    begin
        NextRunEntryNo := 0;
        if RunLog.FindLast() then
            NextRunEntryNo := RunLog."Entry No.";
        NextRunEntryNo += 1;

        RunLog.Init();
        RunLog."Entry No."     := NextRunEntryNo;
        RunLog."Run DateTime"  := RunDateTime;
        RunLog."Lines Checked" := TotalLinesFound;
        RunLog."Lines Posted"  := TotalPostedLines;
        RunLog."Lines Failed"  := TotalErrorLines;
        RunLog.Insert();
    end;

    // ============================================================
    // PROCEDURE: ReadJournalLines
    // Phase B + C of the run.
    //
    // - Reads all Item Journal Lines filtered by OUTPUT / TIMECARD.
    // - Validates each line using ValidateJournalLine().
    // - Valid lines: their Line No. is added to ValidLineNos list.
    // - Invalid lines: error recorded in TempErrorLog, line skipped.
    // ============================================================
    local procedure ReadJournalLines()
    var
        ItemJnlLine: Record "Item Journal Line";
        ValidationError: Text;
    begin
        // Apply the three key filters for our journal
        ItemJnlLine.SetRange("Journal Template Name", OutputTemplateName);
        ItemJnlLine.SetRange("Journal Batch Name", TimecardBatchName);
        ItemJnlLine.SetRange("Entry Type", ItemJnlLine."Entry Type"::Output);

        TotalLinesFound := ItemJnlLine.Count();

        // Nothing to do – summary will show zero counts
        if TotalLinesFound = 0 then
            exit;

        // Loop through every line and decide: valid or skip
        if ItemJnlLine.FindSet() then
            repeat
                ValidationError := '';

                if ValidateJournalLine(ItemJnlLine, ValidationError) then begin
                    // Line is clean – store its Line No. for posting phase
                    ValidLineNos.Add(ItemJnlLine."Line No.");
                    TotalValidLines += 1;
                end else begin
                    // Line failed pre-check – record error and skip entirely
                    // Consumption for this item will also be skipped (see PostValidLines)
                    CollectError(ItemJnlLine, ValidationError, StageValidation);
                    TotalErrorLines += 1;
                end;

            until ItemJnlLine.Next() = 0;
    end;

    // ============================================================
    // PROCEDURE: PostValidLines
    // Phase D of the run.
    //
    // - Iterates the ValidLineNos list (populated by ReadJournalLines).
    // - Re-fetches each line fresh from the database before posting.
    // - Calls TryPostOutputLine() – a [TryFunction] that safely
    //   catches posting errors without crashing the loop.
    // - On success: increments counter, calls ProcessRelatedConsumption.
    // - On failure: records the posting error, continues to next line.
    // ============================================================
    local procedure PostValidLines()
    var
        ItemJnlLine: Record "Item Journal Line";
        ErrorItemJnlLine: Record "Item Journal Line";
        LineNo: Integer;
        PostingError: Text;
    begin
        foreach LineNo in ValidLineNos do begin

            // Re-fetch the line immediately before posting.
            // This guards against another process modifying the line
            // between the validation phase and the posting phase.
            if GetJournalLine(LineNo, ItemJnlLine) then begin

                if TryPostOutputLine(ItemJnlLine) then begin
                    // ---- SUCCESS ----
                    TotalPostedLines += 1;

                    // Codeunit 22 posts the ledger entries but does NOT delete
                    // the journal line. We delete it here so it no longer
                    // appears in the Output Journal after a successful post.
                    ItemJnlLine.Delete();

                    // IMPORTANT RULE:
                    // Consumption is ONLY processed after the output line
                    // for this item has been confirmed posted.
                    // ItemJnlLine still holds Item No. and Order No. in memory
                    // even after the DB record is deleted above.
                    ProcessRelatedConsumption(ItemJnlLine);

                end else begin
                    // ---- POSTING FAILURE ----
                    // TryFunction caught the error. Capture the message now
                    // before any other code call clears it.
                    PostingError := GetLastErrorText();

                    // Because TryFunction rolled back the transaction,
                    // the journal line should still exist – re-fetch for details.
                    if GetJournalLine(LineNo, ErrorItemJnlLine) then
                        CollectError(ErrorItemJnlLine, PostingError, StagePosting)
                    else begin
                        // Line is gone for another reason – build a minimal record
                        Clear(ErrorItemJnlLine);
                        ErrorItemJnlLine."Line No." := LineNo;
                        CollectError(ErrorItemJnlLine, PostingError, StagePosting);
                    end;

                    TotalErrorLines += 1;
                    // Loop continues automatically to the next valid line
                end;

            end;
            // If GetJournalLine returns false the line disappeared between
            // phases (posted by another user, deleted, etc.) – skip silently.

        end;
    end;

    // ============================================================
    // PROCEDURE: ValidateJournalLine
    // Pre-checks one line before posting is attempted.
    //
    // Returns:
    //   TRUE  – line is safe to post
    //   FALSE – line has a problem; ErrorMessage is populated
    //
    // Checks performed:
    //   1. Item No. not blank
    //   2. Item exists in Item table
    //   3. Item is not blocked
    //   4. Posting Date is set
    //   5. Quantity is not zero
    //   6. Unit of Measure Code is set
    //   7. Production Order No. (Order No.) is set
    //      → Comment out check 7 if your setup allows output
    //        posting without a Production Order reference.
    // ============================================================
    local procedure ValidateJournalLine(var ItemJnlLine: Record "Item Journal Line"; var ErrorMessage: Text): Boolean
    var
        Item: Record Item;
    begin
        ErrorMessage := '';

        // 1. Item No. must be filled in
        if ItemJnlLine."Item No." = '' then begin
            ErrorMessage := 'Item No. is blank.';
            exit(false);
        end;

        // 2. Item must exist in the system
        if not Item.Get(ItemJnlLine."Item No.") then begin
            ErrorMessage := StrSubstNo('Item No. %1 does not exist in the system.', ItemJnlLine."Item No.");
            exit(false);
        end;

        // 3. Item must not be blocked for posting
        if Item.Blocked then begin
            ErrorMessage := StrSubstNo('Item %1 is blocked and cannot be posted.', ItemJnlLine."Item No.");
            exit(false);
        end;

        // 4. Posting Date must be present
        if ItemJnlLine."Posting Date" = 0D then begin
            ErrorMessage := 'Posting Date is blank.';
            exit(false);
        end;

        // 5. Quantity must not be zero
        if ItemJnlLine.Quantity = 0 then begin
            ErrorMessage := 'Quantity is zero. Output lines require a non-zero quantity.';
            exit(false);
        end;

        // 6. Unit of Measure Code must be set
        if ItemJnlLine."Unit of Measure Code" = '' then begin
            ErrorMessage := StrSubstNo(
                'Unit of Measure Code is blank for Item %1.',
                ItemJnlLine."Item No.");
            exit(false);
        end;

        // 7. Production Order reference is required for Output posting.
        //    "Order No." on Item Journal Line = the Production Order No.
        //    COMMENT OUT this block if your BC setup does not require it.
        if ItemJnlLine."Order No." = '' then begin
            ErrorMessage := StrSubstNo(
                'Production Order No. (Order No.) is blank for Item %1 on Line %2. ' +
                'Output posting requires a Production Order reference.',
                ItemJnlLine."Item No.",
                ItemJnlLine."Line No.");
            exit(false);
        end;

        // All checks passed
        exit(true);
    end;

    // ============================================================
    // PROCEDURE: TryPostOutputLine   [TryFunction]
    // Posts a single Output Journal line using Codeunit 22.
    //
    // WHY [TryFunction]?
    //   AL [TryFunction] wraps the call so that if BC raises a
    //   runtime error during posting, execution is NOT aborted.
    //   Instead the function returns FALSE and the error message
    //   is available via GetLastErrorText(). The transaction is
    //   automatically rolled back by BC – the journal line is
    //   left untouched for the next run.
    //
    // WHY Codeunit 22 "Item Jnl.-Post Line"?
    //   - Posts a SINGLE item journal line (not the whole batch).
    //   - RunWithCheck() adds field-level validation before writing
    //     ledger entries (item ledger, value entries, capacity).
    //   - Fully SaaS-safe: no .NET interop, no file system access.
    //   - Standard BC pattern for programmatic single-line posting.
    //   - Alternative (Codeunit 5407 Output Jnl.-Post) posts the
    //     whole journal – we deliberately avoid that to keep
    //     line-by-line control.
    // ============================================================
    [TryFunction]
    local procedure TryPostOutputLine(var ItemJnlLine: Record "Item Journal Line")
    var
        ItemJnlPostLine: Codeunit "Item Jnl.-Post Line";
    begin
        // RunWithCheck validates fields, then writes:
        //   - Item Ledger Entry
        //   - Value Entry
        //   - Capacity Ledger Entry (for production output)
        //   - G/L Entries (via value posting)
        // On success, the Item Journal Line record is deleted from the DB.
        ItemJnlPostLine.RunWithCheck(ItemJnlLine);
    end;

    // ============================================================
    // PROCEDURE: ProcessRelatedConsumption
    // *** PLACEHOLDER – NOT YET IMPLEMENTED ***
    //
    // Called ONLY after TryPostOutputLine() succeeds for a line.
    // This enforces the business rule:
    //   "Consumption must not be processed until its output line
    //    has been successfully posted."
    //
    // When implementing:
    //   1. Filter Item Journal Lines by:
    //        Entry Type = Consumption
    //        Order No.  = ItemJnlLine."Order No."
    //   2. Use the same ValidateJournalLine / TryPost pattern above.
    //   3. Collect consumption errors separately (or reuse TempErrorLog
    //      with a different Stage value such as 'Consumption').
    //
    // Key fields available from the just-posted output line:
    //   ItemJnlLine."Item No."         → produced item
    //   ItemJnlLine."Order No."        → Production Order No.
    //   ItemJnlLine."Order Line No."   → Prod. Order Line No.
    //   ItemJnlLine."Posting Date"     → use same date for consumption
    // ============================================================
    local procedure ProcessRelatedConsumption(var ItemJnlLine: Record "Item Journal Line")
    begin
        // TODO: Implement consumption posting here.
        // Do NOT remove this procedure – its existence enforces the
        // ordering rule and makes the integration point explicit.
    end;

    // ============================================================
    // PROCEDURE: CollectError
    // Writes one error record into TempErrorLog (in-memory).
    // Called from both ReadJournalLines and PostValidLines.
    //
    // Stage values:
    //   StageValidation ('Validation') – line failed pre-check
    //   StagePosting    ('Posting')    – line failed during posting
    // ============================================================
    local procedure CollectError(var ItemJnlLine: Record "Item Journal Line"; ErrorMsg: Text; Stage: Text[20])
    begin
        NextEntryNo += 1;

        ErrorLog.Init();
        ErrorLog."Entry No."       := NextEntryNo;
        ErrorLog."Run DateTime"    := RunDateTime;
        ErrorLog."Line No."        := ItemJnlLine."Line No.";
        ErrorLog."Item No."        := ItemJnlLine."Item No.";
        ErrorLog."Document No."    := ItemJnlLine."Document No.";
        ErrorLog."Prod. Order No." := ItemJnlLine."Order No.";  // "Order No." = Prod. Order No.
        ErrorLog.Quantity          := ItemJnlLine.Quantity;
        ErrorLog."Posting Date"    := ItemJnlLine."Posting Date";
        ErrorLog."Location Code"   := ItemJnlLine."Location Code";
        // CopyStr ensures the text fits within the 2048-char field limit
        ErrorLog."Error Message"   := CopyStr(ErrorMsg, 1, MaxStrLen(ErrorLog."Error Message"));
        ErrorLog.Stage             := Stage;

        ErrorLog.Insert();
    end;

    // ============================================================
    // PROCEDURE: BuildSummary
    // Builds the full run summary as a text block.
    //
    // Public so it can also be called from a test page or report.
    // The summary includes:
    //   - Run DateTime
    //   - All counters
    //   - Detailed error table (only if errors exist)
    //
    // NOTIFICATION HOOK:
    //   Pass the return value of this procedure to SendNotification()
    //   when you are ready to wire Teams or Outlook alerts.
    // ============================================================
    procedure BuildSummary(): Text
    var
        SummaryBuilder: TextBuilder;
    begin
        SummaryBuilder.AppendLine('=================================================');
        SummaryBuilder.AppendLine(' SRP Auto Post Output Journal - Run Summary');
        SummaryBuilder.AppendLine('=================================================');
        SummaryBuilder.AppendLine(StrSubstNo('Run Date/Time     : %1', Format(RunDateTime)));
        SummaryBuilder.AppendLine(StrSubstNo('Journal Template  : %1', OutputTemplateName));
        SummaryBuilder.AppendLine(StrSubstNo('Journal Batch     : %1', TimecardBatchName));
        SummaryBuilder.AppendLine('');
        SummaryBuilder.AppendLine(StrSubstNo('Total Lines Found : %1', TotalLinesFound));
        SummaryBuilder.AppendLine(StrSubstNo('Valid Lines       : %1', TotalValidLines));
        SummaryBuilder.AppendLine(StrSubstNo('Posted Lines      : %1', TotalPostedLines));
        SummaryBuilder.AppendLine(StrSubstNo('Failed / Skipped  : %1', TotalErrorLines));

        // Only include the error section when there is something to report
        if TotalErrorLines > 0 then begin
            SummaryBuilder.AppendLine('');
            SummaryBuilder.AppendLine('-------------------------------------------------');
            SummaryBuilder.AppendLine(' ERROR DETAILS');
            SummaryBuilder.AppendLine('-------------------------------------------------');

            ErrorLog.Reset();
            ErrorLog.SetRange("Run DateTime", RunDateTime);   // show only this run's errors
            if ErrorLog.FindSet() then
                repeat
                    SummaryBuilder.AppendLine('');
                    SummaryBuilder.AppendLine(StrSubstNo('  [%1]', ErrorLog.Stage));
                    SummaryBuilder.AppendLine(StrSubstNo('  Line No.     : %1', ErrorLog."Line No."));
                    SummaryBuilder.AppendLine(StrSubstNo('  Item No.     : %1', ErrorLog."Item No."));
                    SummaryBuilder.AppendLine(StrSubstNo('  Document No. : %1', ErrorLog."Document No."));
                    SummaryBuilder.AppendLine(StrSubstNo('  Prod. Order  : %1', ErrorLog."Prod. Order No."));
                    SummaryBuilder.AppendLine(StrSubstNo('  Quantity     : %1', ErrorLog.Quantity));
                    SummaryBuilder.AppendLine(StrSubstNo('  Post Date    : %1', Format(ErrorLog."Posting Date")));
                    SummaryBuilder.AppendLine(StrSubstNo('  Location     : %1', ErrorLog."Location Code"));
                    SummaryBuilder.AppendLine(StrSubstNo('  Error        : %1', ErrorLog."Error Message"));
                    SummaryBuilder.AppendLine('  -----------------------------------------------');
                until ErrorLog.Next() = 0;
        end;

        SummaryBuilder.AppendLine('');
        SummaryBuilder.AppendLine('=================================================');

        // ---- NOTIFICATION INTEGRATION POINT ----
        // When ready to send Teams or Outlook alerts, add this line
        // AFTER the exit below:
        //   SendNotification(SummaryBuilder.ToText());
        // ----------------------------------------

        exit(SummaryBuilder.ToText());
    end;

    // ============================================================
    // PROCEDURE: GetDocumentReference
    // Returns a short human-readable reference for a journal line.
    // Prefers Production Order, falls back to Document No.
    // Used in error messages or any additional logging.
    // ============================================================
    local procedure GetDocumentReference(var ItemJnlLine: Record "Item Journal Line"): Text
    begin
        if ItemJnlLine."Order No." <> '' then
            exit(StrSubstNo('ProdOrder=%1', ItemJnlLine."Order No."));

        if ItemJnlLine."Document No." <> '' then
            exit(StrSubstNo('Doc=%1', ItemJnlLine."Document No."));

        exit('(No Reference)');
    end;

    // ============================================================
    // PROCEDURE: GetJournalLine  (internal helper)
    // Fetches a single Item Journal Line by Line No. within the
    // OUTPUT / TIMECARD batch. Returns FALSE if not found.
    //
    // Used by PostValidLines to re-fetch lines fresh from the DB
    // both before posting and after a posting failure.
    // ============================================================
    local procedure GetJournalLine(LineNo: Integer; var ItemJnlLine: Record "Item Journal Line"): Boolean
    begin
        ItemJnlLine.SetRange("Journal Template Name", OutputTemplateName);
        ItemJnlLine.SetRange("Journal Batch Name", TimecardBatchName);
        ItemJnlLine.SetRange("Line No.", LineNo);
        exit(ItemJnlLine.FindFirst());
    end;

    // ============================================================
    // PROCEDURE: SendNotification  *** PLACEHOLDER ***
    // TODO: Wire Teams or Outlook notification here.
    //
    // Option A – BC Email (SaaS-safe):
    //   Use Codeunit "Email" (ID 8901) with a configured connector.
    //   Requires email connector setup in BC Admin Center.
    //   Pass SummaryText as the email body.
    //
    // Option B – Microsoft Teams via Power Automate:
    //   Create a custom API Page in this extension.
    //   Power Automate polls or subscribes to it via a webhook.
    //   Pass SummaryText as the payload property.
    //
    // Option C – BC Teams App (if configured in your tenant):
    //   Use the built-in BC Teams notification infrastructure.
    //
    // In all cases: pass SummaryText as the notification body.
    // Call this procedure at the end of BuildSummary() when ready.
    // ============================================================
    local procedure SendNotification(SummaryText: Text)
    begin
        // TODO: Implement notification delivery.
        // Remove the SummaryText parameter warning suppressor below
        // once you start implementing this procedure.
        if SummaryText = '' then  // prevents "unused parameter" warning
            exit;
    end;
}
