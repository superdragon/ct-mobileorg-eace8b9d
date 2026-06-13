//
//  SyncManager.h
//  MobileOrg
//
//  Created by Richard Moreland on 9/30/09.
//  Copyright 2009 Richard Moreland.
//
//  This program is free software; you can redistribute it and/or
//  modify it under the terms of the GNU General Public License
//  as published by the Free Software Foundation; either version 2
//  of the License, or (at your option) any later version.
//
//  This program is distributed in the hope that it will be useful,
//  but WITHOUT ANY WARRANTY; without even the implied warranty of
//  MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
//  GNU General Public License for more details.
//
//  You should have received a copy of the GNU General Public License
//  along with this program; if not, write to the Free Software
//  Foundation, Inc., 51 Franklin Street, Fifth Floor, Boston, MA  02110-1301, USA.
//

#import <Foundation/Foundation.h>
#import "TransferManagerDelegate.h"

@class ChecksumFileParser;
@class OrgFileParser;
@class EditsFileParser;
@class TransferManager;

typedef enum {
    SyncManagerTransferStateIdle,
    SyncManagerTransferStateDownloadingEditsFile,
    SyncManagerTransferStateUploadingEmptyEditsFile,
    SyncManagerTransferStateUploadingLocalChanges,
    SyncManagerTransferStateDownloadingChecksums,
    SyncManagerTransferStateDownloadingOrgFiles,
} SyncManagerTransferState;

@interface SyncManager : NSObject <TransferManagerDelegate> {
    SyncManagerTransferState currentState;

    ChecksumFileParser *checksumParser;
    OrgFileParser *orgFileParser;
    EditsFileParser *editsFileParser;

    NSMutableArray *downloadedFiles;

    NSString *transferState;
    NSString *transferFilename;
    int progressTotal;
    int progressCurrent;

    bool changedEditsFile;

    // Single-flight guard. `running` is true between sync start and terminal
    // teardown (syncDone/abort). A request that arrives while running sets
    // `resyncRequested` so exactly one extra pass runs afterwards (coalesce).
    BOOL running;
    BOOL resyncRequested;

    // ObjectIDs captured at the moment we build the upload file, so that after
    // a successful upload we delete ONLY what we pushed -- edits/notes created
    // mid-sync are not in these lists and therefore survive.
    NSMutableArray<NSManagedObjectID*> *pushedEditActionIDs;
    NSMutableArray<NSManagedObjectID*> *pushedNoteIDs;
}

@property (nonatomic, copy) NSString *transferState;
@property (nonatomic, copy) NSString *transferFilename;
@property (nonatomic) int progressTotal;
@property (nonatomic) int progressCurrent;

// YES while a sync is in flight. Drives the sync button state and lets
// auto-sync triggers avoid colliding with an in-progress sync.
@property (nonatomic, readonly, getter=isSyncing) BOOL syncing;

// Test-only: when non-nil, -transferManager returns this instead of the
// backend selected by Settings.serverMode, allowing tests to inject a mock.
@property (nonatomic, strong) TransferManager *injectedTransferManager;

+ (SyncManager*)instance;
- (void)sync;
- (void)abort;

- (void)updateStatus;

@end
