# Copyright 2025-2026 Coder, Kyle J. (github.com/KCoderVA)
# Licensed under the Apache License, Version 2.0. See LICENSE.

# Pester 5 tests for the seat logic. Run: Invoke-Pester .\tests
BeforeAll {
    . "$PSScriptRoot\..\src\variants\optionAC_inboxIngest\share\lib\SchedulerCommon.ps1"
    $script:sessions = @(
        [pscustomobject]@{ sessionKey = 'A'; seatsMax = 2; seatsHeld = 0 },
        [pscustomobject]@{ sessionKey = 'B'; seatsMax = 3; seatsHeld = 1 }
    )
    function New-Sub($id, $utc, $email, $keys) {
        [pscustomobject]@{ submissionId = $id; submittedUtc = $utc; email = $email; name = $email; role = 'Test'; sessionKeys = $keys }
    }
}

Describe 'Resolve-Submissions' {
    It 'confirms up to capacity and waitlists the rest, in submitted order' {
        $subs = @(
            (New-Sub 's3' '2027-01-01T00:00:03Z' 'c@x.gov' @('A')),
            (New-Sub 's1' '2027-01-01T00:00:01Z' 'a@x.gov' @('A')),
            (New-Sub 's2' '2027-01-01T00:00:02Z' 'b@x.gov' @('A'))
        )
        $rows = Resolve-Submissions -Sessions $sessions -Ledger @() -Submissions $subs
        ($rows | Where-Object status -eq 'Confirmed').email | Should -Be @('a@x.gov', 'b@x.gov')
        ($rows | Where-Object status -eq 'Waitlisted').email | Should -Be @('c@x.gov')
    }
    It 'counts existing confirmed rows and seats held back' {
        $ledger = @([pscustomobject]@{ submissionId = 'old'; sessionKey = 'B'; email = 'z@x.gov'; status = 'Confirmed' })
        $rows = Resolve-Submissions -Sessions $sessions -Ledger $ledger -Submissions @((New-Sub 's1' '2027-01-01T00:00:01Z' 'a@x.gov' @('B')), (New-Sub 's2' '2027-01-01T00:00:02Z' 'b@x.gov' @('B')))
        @($rows | Where-Object status -eq 'Confirmed').Count | Should -Be 1   # 3 max - 1 held - 1 taken = 1 left
        @($rows | Where-Object status -eq 'Waitlisted').Count | Should -Be 1
    }
    It 'marks repeat sign-ups and unknown sessions' {
        $ledger = @([pscustomobject]@{ submissionId = 'old'; sessionKey = 'A'; email = 'a@x.gov'; status = 'Confirmed' })
        $rows = Resolve-Submissions -Sessions $sessions -Ledger $ledger -Submissions @((New-Sub 's1' '2027-01-01T00:00:01Z' 'A@x.gov' @('A', 'ZZZ')))
        ($rows | Where-Object sessionKey -eq 'A').status | Should -Be 'Duplicate'
        ($rows | Where-Object sessionKey -eq 'ZZZ').status | Should -Be 'Rejected'
    }
    It 'gives the same answer however often it is run on the same ledger' {
        $sub = @((New-Sub 's1' '2027-01-01T00:00:01Z' 'a@x.gov' @('A')))
        $first = Resolve-Submissions -Sessions $sessions -Ledger @() -Submissions $sub
        $summary1 = Get-SeatSummary -Sessions $sessions -Ledger $first
        $second = Resolve-Submissions -Sessions $sessions -Ledger $first -Submissions @()
        $second.Count | Should -Be 0
        (Get-SeatSummary -Sessions $sessions -Ledger $first)[0].seatsTaken | Should -Be $summary1[0].seatsTaken
    }
}

Describe 'Get-SeatSummary' {
    It 'reports taken, available, waitlisted and status from the ledger only' {
        $ledger = @(
            [pscustomobject]@{ sessionKey = 'A'; status = 'Confirmed' }, [pscustomobject]@{ sessionKey = 'A'; status = 'Confirmed' },
            [pscustomobject]@{ sessionKey = 'A'; status = 'Waitlisted' }, [pscustomobject]@{ sessionKey = 'A'; status = 'Cancelled' }
        )
        $a = (Get-SeatSummary -Sessions $sessions -Ledger $ledger) | Where-Object sessionKey -eq 'A'
        $a.seatsTaken | Should -Be 2
        $a.seatsAvailable | Should -Be 0
        $a.seatsWaitlisted | Should -Be 1
        $a.status | Should -Be 'Full'
    }
}

Describe 'Test-SubmissionShape' {
    It 'rejects bad e-mail and empty session lists' {
        (Test-SubmissionShape ([pscustomobject]@{ email = 'nope'; role = 'r'; sessionKeys = @() })).Count | Should -BeGreaterThan 0
        (Test-SubmissionShape ([pscustomobject]@{ email = 'a@b.gov'; role = 'r'; sessionKeys = @('A') })).Count | Should -Be 0
    }
}
