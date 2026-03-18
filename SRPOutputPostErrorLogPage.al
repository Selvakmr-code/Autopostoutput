// ============================================================
// FILE   : SRPOutputPostErrorLogPage.al
// OBJECT : Page 80101  "SRP Output Post Error Log"
// PURPOSE: List page to view all auto-post errors stored in
//          Table 80101 "SRP Output Post Error Log".
//
// HOW TO OPEN IN BC:
//   Search "SRP Output Post Error Log" in the Tell Me bar, or
//   navigate via your Role Center / department menu.
//
// COLUMNS:
//   Run DateTime   – which auto-post run produced the error
//   Stage          – Validation (pre-check) or Posting (live post)
//   Item No.       – the item that failed
//   Prod. Order No.– the production order reference
//   Document No.   – journal Document No. (if set)
//   Line No.       – Item Journal Line No.
//   Posting Date   – date on the journal line
//   Quantity       – quantity on the journal line
//   Location Code  – location on the journal line
//   Error Message  – full BC error text
// ============================================================
namespace DefaultPublisher.Autopostoutput;

page 80101 "SRP Output Post Error Log"
{
    Caption = 'SRP Output Post Error Log';
    PageType = List;
    SourceTable = "SRP Output Post Error Log";
    ApplicationArea = All;
    UsageCategory = Lists;
    Editable = false;

    layout
    {
        area(Content)
        {
            repeater(Errors)
            {
                field("Run DateTime"; Rec."Run DateTime")
                {
                    ApplicationArea = All;
                    ToolTip = 'The date and time of the auto-post run that produced this error.';
                }
                field(Stage; Rec.Stage)
                {
                    ApplicationArea = All;
                    ToolTip = 'Validation = failed before posting was attempted. Posting = failed during the actual posting.';
                }
                field("Item No."; Rec."Item No.")
                {
                    ApplicationArea = All;
                    ToolTip = 'The item number from the failed journal line.';
                }
                field("Prod. Order No."; Rec."Prod. Order No.")
                {
                    ApplicationArea = All;
                    ToolTip = 'The Production Order number from the failed journal line.';
                }
                field("Document No."; Rec."Document No.")
                {
                    ApplicationArea = All;
                    ToolTip = 'The document number from the failed journal line.';
                }
                field("Line No."; Rec."Line No.")
                {
                    ApplicationArea = All;
                    ToolTip = 'The line number of the failed Item Journal Line.';
                }
                field("Posting Date"; Rec."Posting Date")
                {
                    ApplicationArea = All;
                    ToolTip = 'The posting date on the failed journal line.';
                }
                field(Quantity; Rec.Quantity)
                {
                    ApplicationArea = All;
                    ToolTip = 'The quantity on the failed journal line.';
                }
                field("Location Code"; Rec."Location Code")
                {
                    ApplicationArea = All;
                    ToolTip = 'The location code on the failed journal line.';
                }
                field("Error Message"; Rec."Error Message")
                {
                    ApplicationArea = All;
                    ToolTip = 'The full error message returned by Business Central.';
                }
                field("Entry No."; Rec."Entry No.")
                {
                    ApplicationArea = All;
                    ToolTip = 'Unique entry number.';
                }
            }
        }
    }

    actions
    {
        area(Processing)
        {
            action(DeleteOldEntries)
            {
                Caption = 'Delete Entries Older Than 30 Days';
                ApplicationArea = All;
                Image = Delete;
                ToolTip = 'Permanently delete error log entries that are more than 30 days old.';

                trigger OnAction()
                var
                    OldEntries: Record "SRP Output Post Error Log";
                    CutoffDateTime: DateTime;
                begin
                    CutoffDateTime := CreateDateTime(CalcDate('<-30D>', Today()), 0T);
                    OldEntries.SetFilter("Run DateTime", '<%1', CutoffDateTime);
                    if OldEntries.IsEmpty() then begin
                        Message('No entries older than 30 days were found.');
                        exit;
                    end;
                    if Confirm('Delete all error log entries older than 30 days?', false) then begin
                        OldEntries.DeleteAll();
                        Message('Old entries deleted.');
                    end;
                end;
            }
        }
    }
}
