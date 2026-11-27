

#![allow(unexpected_cfgs)]

use solana_program::{
    account_info::{next_account_info, AccountInfo},
    entrypoint,
    entrypoint::ProgramResult,
    log::sol_log_data,
    program_error::ProgramError,
    pubkey::Pubkey,
};

entrypoint!(process_instruction);

pub const TAG_RING: u8 = 1;
pub const TAG_ANSWER: u8 = 2;
pub const TAG_AUDIO: u8 = 3;
pub const TAG_HANGUP: u8 = 4;

pub fn process_instruction(
    _program_id: &Pubkey,
    accounts: &[AccountInfo],
    instruction_data: &[u8],
) -> ProgramResult {
    let mut iter = accounts.iter();
    let signer = next_account_info(&mut iter)?;
    if !signer.is_signer {
        return Err(ProgramError::MissingRequiredSignature);
    }

    let (tag, rest) = instruction_data
        .split_first()
        .ok_or(ProgramError::InvalidInstructionData)?;
    if !(TAG_RING..=TAG_HANGUP).contains(tag) {
        return Err(ProgramError::InvalidInstructionData);
    }
    let (call_id, body) = rest
        .split_at_checked(8)
        .ok_or(ProgramError::InvalidInstructionData)?;

    if *tag == TAG_AUDIO {
        let (seq, sealed) = body
            .split_at_checked(4)
            .ok_or(ProgramError::InvalidInstructionData)?;
        if sealed.is_empty() {
            return Err(ProgramError::InvalidInstructionData);
        }
        sol_log_data(&[&[*tag], signer.key.as_ref(), call_id, seq, sealed]);
    } else {
        sol_log_data(&[&[*tag], signer.key.as_ref(), call_id, body]);
    }
    Ok(())
}
