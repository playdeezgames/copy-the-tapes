# Copy the Tapes: design record

## The user's decisions (December 11, 2026)

- "we are going to be making a game about copying vhs tapes in the same visual style as load the truck, drive
  the truck, boxes in boxes."
- Cardboard sleeves only: "we aren't going to do clamshell cases."
- A little box holds tapes "1 high, 2 wide, and 8 deep, to roughly give us a 8x8x8 inch little box" (16).
- "put the master tape into one side of the copier, a blank tape into the other side of the copier, and press
  the copy button. to start the copy. the master tape has to be rewound, which is a different button on the
  tape copier." Controlled like Load the Truck. "the copy itself should take some time, after which the
  copied tape needs to be rewound as well." Sleeves "come flat, and have to be folded into shape. once the
  tape is sleeved, it can be put into a little box, then put onto a conveyor belt to go elsewhere (i.e. to
  boxes-in-boxes)".
- "each tape has its own rewind button."
- Picked from offered choices: work while it copies; folding a sleeve takes several presses; little boxes
  come flat and are folded; endless (no rounds, no results card); a full box gets flaps closed and taped before
  the belt; little boxes are folded at their own table.
- "Start building."

## First playable (December 11, 2026; provisional choices, confirm with the user)

- "Copy the Tapes" is a working name.
- Load the Truck's controls: W/S or Up/Down walk, Q/E or Left/Right turn, A/D sidestep, Space/Enter/gamepad A
  uses whatever is faced. One thing carried at a time. Its renderer and palette, with the camera a little
  further back (0.7 of a cell) and pitched down 25 degrees so tables and the copier's front read.
- The room is 7 by 6 cells. North wall: the master's shelf, then the copier's three units (master deck, COPY,
  copy deck). West wall: blank tapes, flat sleeves, the sleeve table. East wall: flat boxes, the box table, the
  belt, which runs out through a hole in the wall.
- The master starts on its shelf, played to the end. A deck with a tape at its end rewinds when pressed (its
  own REWIND button, lit while it runs); a rewound tape comes out when pressed. A copy can only leave the deck
  rewound. Nothing in a deck moves while it copies.
- COPY needs the master in and rewound and a blank in the copy deck. A copy takes 30 seconds, a rewind 6;
  both decks can rewind at once.
- Sleeves fold in 3 presses at the sleeve table; a rewound copy goes into the folded sleeve there, and the
  sleeved copy is picked up. Little boxes fold in 3 presses at the box table, take 16 sleeved copies standing
  2 wide and 8 deep, then a press closes the flaps and a press tapes it. The taped box goes on the belt and
  rides out in 3 seconds. Folding and taping need empty hands.
- Every pile is endless and anything picked up can be put back where it came from, so nothing gets stuck.
- Colours: room green, copier and belt cyan, cardboard amber (as in the other box games), blanks and copies
  magenta, the master orange; the faced station white.
- HUD: tapes in the box, boxes shipped, time; the copier's state; what is held; the bottom line names the
  faced station and what pressing does, or the last message.
- Copies made and boxes shipped are kept in `localStorage`; the room itself starts fresh each visit.
- Sounds: step, bump, pick, drop, deck clunk, button, rewound, copied chime, fold, tape, belt.

## The user's findings

- December 11, 2026: "the outgoing conveyor belt looks jank". It was a flat sheet with no frame or legs, and
  through a hole the full width of its cell the belt could be seen carrying on into empty space. Fixed the
  same day: a framed conveyor on four legs with rollers, through a hole just big enough for it and a box,
  into a short dark tunnel with a strip curtain; the riding box is cut at the wall so each half is drawn in
  its own pass. Also fixed then: with the player's back to a wall the camera (0.7 of a cell back) stood
  outside the room and the wall blacked out the view; walls are now drawn only from inside the room.
