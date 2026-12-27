use anchor_lang::prelude::*;
use anchor_lang::solana_program::hash::hashv;
use anchor_spl::token::{self, Mint, Token, TokenAccount, Transfer};

declare_id!("11111111111111111111111111111111"); // run `anchor keys sync`

const CHAINS: usize = 67;
const HEIGHT: usize = 16;
const BUF: usize = (CHAINS + HEIGHT) * 32;

#[program]
pub mod pq_attest {
    use super::*;

    pub fn initialize(ctx: Context<Initialize>) -> Result<()> {
        let c = &mut ctx.accounts.config;
        c.admin = ctx.accounts.admin.key();
        c.mint = ctx.accounts.mint.key();
        Ok(())
    }

    pub fn advance_epoch(ctx: Context<Advance>) -> Result<()> {
        let c = &mut ctx.accounts.config;
        c.epoch += 1;
        c.active = c.active.checked_add(c.pending).ok_or(Err_::Math)?;
        c.pending = 0;
        Ok(())
    }

    pub fn register(ctx: Context<Register>, root: [u8; 32], stake: u64) -> Result<()> {
        require!(stake > 0, Err_::Stake);
        token::transfer(
            CpiContext::new(ctx.accounts.token_program.to_account_info(), Transfer {
                from: ctx.accounts.source.to_account_info(),
                to: ctx.accounts.vault.to_account_info(),
                authority: ctx.accounts.authority.to_account_info(),
            }),
            stake,
        )?;
        let c = &mut ctx.accounts.config;
        c.pending = c.pending.checked_add(stake).ok_or(Err_::Math)?;
        let v = &mut ctx.accounts.validator;
        v.root = root;
        v.stake = stake;
        v.joined = c.epoch + 1;
        Ok(())
    }

    pub fn open(ctx: Context<Open>, digest: [u8; 32], src_chain: u64, outbox: [u8; 20],
                nonce: u64, payload_hash: [u8; 32]) -> Result<()> {
        let expected = hashv(&[b"PQBL_MSG", crate::ID.as_ref(), &src_chain.to_le_bytes(),
                               &outbox, &nonce.to_le_bytes(), &payload_hash]).to_bytes();
        require!(digest == expected, Err_::Digest);
        require!(nonce < (1 << HEIGHT), Err_::Nonce);
        let c = &ctx.accounts.config;
        require!(c.active > 0, Err_::Stake);
        let a = &mut ctx.accounts.attestation;
        a.digest = digest;
        a.nonce = nonce;
        a.epoch = c.epoch;
        a.total = c.active;
        Ok(())
    }

    pub fn write_chunk(ctx: Context<Write>, offset: u16, data: Vec<u8>) -> Result<()> {
        let vote = &mut ctx.accounts.vote;
        if vote.buf.is_empty() {
            vote.buf = vec![0; BUF];
        }
        let start = offset as usize;
        let end = start.checked_add(data.len()).ok_or(Err_::Math)?;
        require!(end <= BUF, Err_::Bounds);
        vote.buf[start..end].copy_from_slice(&data);
        Ok(())
    }

    pub fn verify(ctx: Context<Verify>) -> Result<()> {
        let a = &mut ctx.accounts.attestation;
        let v = &ctx.accounts.validator;
        let vote = &mut ctx.accounts.vote;
        require!(!vote.verified, Err_::Replay);
        require!(v.joined <= a.epoch, Err_::Inactive);
        require!(vote.buf.len() == BUF, Err_::Bounds);

        let digits = digits(&a.digest);
        let mut pk = Vec::with_capacity(1 + CHAINS * 32);
        pk.push(1u8);
        for i in 0..CHAINS {
            let mut x = [0u8; 32];
            x.copy_from_slice(&vote.buf[i * 32..(i + 1) * 32]);
            for step in digits[i]..15 {
                x = hashv(&[&[0u8, i as u8, step], &x]).to_bytes();
            }
            pk.extend_from_slice(&x);
        }
        let mut node = hashv(&[&pk]).to_bytes();
        for h in 0..HEIGHT {
            let at = (CHAINS + h) * 32;
            let sib = &vote.buf[at..at + 32];
            node = if (a.nonce >> h) & 1 == 0 {
                hashv(&[&[2u8], &node, sib]).to_bytes()
            } else {
                hashv(&[&[2u8], sib, &node]).to_bytes()
            };
        }
        require!(node == v.root, Err_::Signature);

        vote.verified = true;
        a.signed = a.signed.checked_add(v.stake).ok_or(Err_::Math)?;
        a.finalized = (a.signed as u128) * 3 > (a.total as u128) * 2;
        Ok(())
    }
}

fn digits(d: &[u8; 32]) -> [u8; CHAINS] {
    let mut out = [0u8; CHAINS];
    for (i, b) in d.iter().enumerate() {
        out[2 * i] = b >> 4;
        out[2 * i + 1] = b & 15;
    }
    let sum: u16 = out[..64].iter().map(|&x| 15 - x as u16).sum();
    out[64] = ((sum >> 8) & 15) as u8;
    out[65] = ((sum >> 4) & 15) as u8;
    out[66] = (sum & 15) as u8;
    out
}

#[account]
#[derive(InitSpace)]
pub struct Config { pub admin: Pubkey, pub mint: Pubkey, pub epoch: u64, pub active: u64, pub pending: u64 }

#[account]
#[derive(InitSpace)]
pub struct Validator { pub root: [u8; 32], pub stake: u64, pub joined: u64 }

#[account]
#[derive(InitSpace)]
pub struct Attestation { pub digest: [u8; 32], pub nonce: u64, pub epoch: u64, pub total: u64, pub signed: u64, pub finalized: bool }

#[account]
#[derive(InitSpace)]
pub struct Vote { pub verified: bool, #[max_len(2656)] pub buf: Vec<u8> }

#[derive(Accounts)]
pub struct Initialize<'info> {
    #[account(init, payer = admin, space = 8 + Config::INIT_SPACE, seeds = [b"config"], bump)]
    pub config: Account<'info, Config>,
    pub mint: Account<'info, Mint>,
    #[account(init, payer = admin, seeds = [b"vault"], bump, token::mint = mint, token::authority = config)]
    pub vault: Account<'info, TokenAccount>,
    // Deploy script must call this immediately: first caller becomes admin.
    #[account(mut)]
    pub admin: Signer<'info>,
    pub token_program: Program<'info, Token>,
    pub system_program: Program<'info, System>,
}

#[derive(Accounts)]
pub struct Advance<'info> {
    #[account(mut, seeds = [b"config"], bump, has_one = admin)]
    pub config: Account<'info, Config>,
    pub admin: Signer<'info>,
}

#[derive(Accounts)]
pub struct Register<'info> {
    #[account(mut, seeds = [b"config"], bump)]
    pub config: Account<'info, Config>,
    #[account(init, payer = authority, space = 8 + Validator::INIT_SPACE,
              seeds = [b"validator", authority.key().as_ref()], bump)]
    pub validator: Account<'info, Validator>,
    #[account(mut, token::mint = config.mint)]
    pub source: Account<'info, TokenAccount>,
    #[account(mut, seeds = [b"vault"], bump)]
    pub vault: Account<'info, TokenAccount>,
    #[account(mut)]
    pub authority: Signer<'info>,
    pub token_program: Program<'info, Token>,
    pub system_program: Program<'info, System>,
}

#[derive(Accounts)]
#[instruction(digest: [u8; 32])]
pub struct Open<'info> {
    #[account(seeds = [b"config"], bump)]
    pub config: Account<'info, Config>,
    #[account(init, payer = payer, space = 8 + Attestation::INIT_SPACE, seeds = [b"att", digest.as_ref()], bump)]
    pub attestation: Account<'info, Attestation>,
    #[account(mut)]
    pub payer: Signer<'info>,
    pub system_program: Program<'info, System>,
}

#[derive(Accounts)]
pub struct Write<'info> {
    pub attestation: Account<'info, Attestation>,
    #[account(init_if_needed, payer = authority, space = 8 + Vote::INIT_SPACE,
              seeds = [b"vote", attestation.key().as_ref(), authority.key().as_ref()], bump)]
    pub vote: Account<'info, Vote>,
    #[account(mut)]
    pub authority: Signer<'info>,
    pub system_program: Program<'info, System>,
}

#[derive(Accounts)]
pub struct Verify<'info> {
    #[account(mut)]
    pub attestation: Account<'info, Attestation>,
    #[account(seeds = [b"validator", authority.key().as_ref()], bump)]
    pub validator: Account<'info, Validator>,
    #[account(mut, seeds = [b"vote", attestation.key().as_ref(), authority.key().as_ref()], bump)]
    pub vote: Account<'info, Vote>,
    pub authority: Signer<'info>,
}

#[error_code]
pub enum Err_ { Math, Stake, Digest, Nonce, Bounds, Replay, Inactive, Signature }
